#!/usr/bin/env python3
"""Keep the font packages on the latest stable upstream fonts and the latest OpenAvalon.Runtime.

  update-upstream.py update          rewrite the pins in place; prints what changed
  update-upstream.py notes <csproj>  release notes for that package's current version
  update-upstream.py info <csproj>   "<PackageId> <Version>" of that package

Pins live in MSBuild properties: Upstream* and Version in each src/<Family>/<Family>.csproj, OpenAvalonRuntimeVersion
in Directory.Build.props. Package version = upstream version (normalized, at least two parts) plus a packaging
revision: a new upstream release resets the revision to 0, an OpenAvalon.Runtime update alone increments it.

A stable upstream release is a non-draft, non-prerelease GitHub release whose tag is v<number>[.<number>...].
GITHUB_TOKEN (or GH_TOKEN) is used for the GitHub API and the lextudio NuGet feed.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROPS = ROOT / "Directory.Build.props"
FEED_INDEX = "https://nuget.pkg.github.com/lextudio/download/openavalon.runtime/index.json"
STABLE_TAG = re.compile(r"^v(\d+(?:\.\d+)*)$")


def token() -> str:
    value = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if not value:
        sys.exit("GITHUB_TOKEN or GH_TOKEN is required")
    return value


def get_json(url: str, nuget: bool = False):
    request = urllib.request.Request(url, headers={"User-Agent": "lextudio-fonts-updater"})
    if nuget:
        # GitHub Packages accepts any user name with a token as the password.
        import base64
        basic = base64.b64encode(f"gh:{token()}".encode()).decode()
        request.add_header("Authorization", f"Basic {basic}")
    else:
        request.add_header("Authorization", f"Bearer {token()}")
        request.add_header("Accept", "application/vnd.github+json")
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def read_property(text: str, name: str) -> str:
    match = re.search(rf"<{name}>([^<]*)</{name}>", text)
    if not match:
        raise KeyError(name)
    return match.group(1).strip()


def write_property(text: str, name: str, value: str) -> str:
    updated, count = re.subn(rf"<{name}>[^<]*</{name}>", f"<{name}>{value}</{name}>", text, count=1)
    if count != 1:
        raise KeyError(name)
    return updated


def numeric(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in version.split("."))


def package_base(upstream_version: str) -> str:
    parts = list(numeric(upstream_version))
    while len(parts) < 2:
        parts.append(0)
    return ".".join(str(part) for part in parts)


def nuget_key(version: str):
    """Sort key following NuGet SemVer 2 precedence."""
    core, _, prerelease = version.partition("-")
    core_key = tuple(int(part) for part in core.split("+")[0].split("."))
    if not prerelease:
        return core_key, (1,)
    identifiers = []
    for part in prerelease.split("+")[0].split("."):
        identifiers.append((0, int(part), "") if part.isdigit() else (1, 0, part.lower()))
    return core_key, (0, tuple(identifiers))


_releases: dict[str, tuple[str, dict]] = {}


def latest_stable(repository: str) -> tuple[str, dict]:
    if repository not in _releases:
        best = None
        for page in range(1, 6):
            releases = get_json(f"https://api.github.com/repos/{repository}/releases?per_page=100&page={page}")
            for release in releases:
                match = STABLE_TAG.match(release["tag_name"])
                if release["draft"] or release["prerelease"] or not match:
                    continue
                if best is None or numeric(match.group(1)) > numeric(best[0]):
                    best = (match.group(1), release)
            if len(releases) < 100:
                break
        if best is None:
            sys.exit(f"{repository}: no stable v<number> release found")
        _releases[repository] = best
    return _releases[repository]


def asset_sha256(release: dict, name: str) -> str:
    for asset in release["assets"]:
        if asset["name"] != name:
            continue
        digest = asset.get("digest") or ""
        if digest.startswith("sha256:"):
            return digest.removeprefix("sha256:")
        hasher = hashlib.sha256()
        with urllib.request.urlopen(asset["browser_download_url"], timeout=600) as response:
            for chunk in iter(lambda: response.read(1 << 20), b""):
                hasher.update(chunk)
        return hasher.hexdigest()
    sys.exit(f"{release['html_url']}: asset {name} not found")


def projects() -> list[Path]:
    return sorted(path for path in (ROOT / "src").glob("*/*.csproj"))


def update() -> int:
    changes: list[str] = []

    props = PROPS.read_text()
    pinned_runtime = read_property(props, "OpenAvalonRuntimeVersion")
    versions = get_json(FEED_INDEX, nuget=True)["versions"]
    latest_runtime = max(versions, key=nuget_key)
    runtime_changed = nuget_key(latest_runtime) > nuget_key(pinned_runtime)
    if runtime_changed:
        PROPS.write_text(write_property(props, "OpenAvalonRuntimeVersion", latest_runtime))
        changes.append(f"OpenAvalon.Runtime {pinned_runtime} -> {latest_runtime}")

    for path in projects():
        text = path.read_text()
        package = read_property(text, "PackageId")
        repository = read_property(text, "UpstreamRepository")
        pinned = read_property(text, "UpstreamVersion")
        version = read_property(text, "Version")

        # A package with UpstreamHold stays on its upstream version and only follows OpenAvalon.Runtime.
        hold = "<UpstreamHold>true</UpstreamHold>" in text
        upstream, release = (pinned, None) if hold else latest_stable(repository)
        if numeric(upstream) > numeric(pinned):
            asset = read_property(text, "UpstreamAsset").replace("{version}", upstream)
            text = write_property(text, "UpstreamVersion", upstream)
            text = write_property(text, "UpstreamSha256", asset_sha256(release, asset))
            new_version = package_base(upstream) + ".0"
            changes.append(f"{package} {version} -> {new_version} (upstream {pinned} -> {upstream})")
        elif runtime_changed:
            base, _, revision = version.rpartition(".")
            new_version = f"{base}.{int(revision) + 1}"
            changes.append(f"{package} {version} -> {new_version} (OpenAvalon.Runtime {latest_runtime})")
        else:
            continue
        path.write_text(write_property(text, "Version", new_version))

    print("\n".join(changes) if changes else "up to date")
    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a") as handle:
            handle.write(f"changed={'true' if changes else 'false'}\n")
    return 0


def notes(project: str) -> int:
    text = Path(project).read_text()
    repository = read_property(text, "UpstreamRepository")
    upstream = read_property(text, "UpstreamVersion")
    runtime = read_property(PROPS.read_text(), "OpenAvalonRuntimeVersion")
    print(f"- Fonts: [{repository} v{upstream}](https://github.com/{repository}/releases/tag/v{upstream})")
    print(f"- OpenAvalon.Runtime: {runtime}")
    print(f"- Archive SHA-256: `{read_property(text, 'UpstreamSha256')}`")
    return 0


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "update":
        sys.exit(update())
    if len(sys.argv) == 3 and sys.argv[1] == "notes":
        sys.exit(notes(sys.argv[2]))
    if len(sys.argv) == 3 and sys.argv[1] == "info":
        project_text = Path(sys.argv[2]).read_text()
        print(read_property(project_text, "PackageId"), read_property(project_text, "Version"))
        sys.exit(0)
    sys.exit(__doc__)
