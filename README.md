# LeXtudio font packages

NuGet packages that put unmodified font files next to an application, under `data/fonts/<Family>/` in the
build and publish output, plus a small accessor assembly that loads them as OpenAvalon `TtfFont` faces (namespace
`ProGPU.Text`, in the package `OpenAvalon.Runtime`). Any font stack that reads a directory can use the files directly
(for OpenAvalon WPF, `ApplicationFonts.AddDirectory("data/fonts")`); code that draws with OpenAvalon's own text classes
can use the accessors.

| Package | Family | Upstream version | Files |
|---|---|---|---|
| `LeXtudio.Fonts.OpenMono` | `OpenMono` | 1.002 | Regular, Bold, Italic, BoldItalic (Normal width) |
| `LeXtudio.Fonts.OpenMonoNerd` | `OpenMono Nerd` | 1.002 | Regular, Bold, Italic, BoldItalic |
| `LeXtudio.Fonts.MapleMonoCN` | `Maple Mono CN` | 7.9 | Regular, Bold, Italic, BoldItalic |
| `LeXtudio.Fonts.Inter` | `Inter` | 4.1 | Regular, Bold, Italic, BoldItalic (static faces) |

## Using them

The packages are on nuget.org. Newer ones, built against the newest OpenAvalon.Runtime, come first to the lextudio
GitHub Packages feed (`https://nuget.pkg.github.com/lextudio/index.json`).

```xml
<PackageReference Include="LeXtudio.Fonts.OpenMono" Version="1.2.15" />
```

```csharp
using LeXtudio.Fonts;
using ProGPU.Text;                                         // TtfFont, from OpenAvalon.Runtime

OpenMonoFontFamily.RegisterFonts();                        // "OpenMono", four faces, read on first use
MapleMonoCNFontFamily.RegisterFonts(isFallback: true);     // CJK fallback behind it
TtfFont bold = OpenMonoFontFamily.GetFont(700);
```

Each family class (`OpenMonoFontFamily`, `OpenMonoNerdFontFamily`, `MapleMonoCNFontFamily`, `InterFontFamily`) has
`FamilyName`, `Regular`, `Bold`, `Italic`, `BoldItalic`, `GetFont(weight, slant)`, `RegisterFonts(manager,
isFallback)`, and `Directory` (default `data/fonts/<Family>` under `AppContext.BaseDirectory`; set it before
the first face loads if the files live elsewhere).

MSBuild properties (set them in the consuming project):

- `LeXtudioFontsDirectory`: output subdirectory, default `data/fonts`.
- `LeXtudioFontsCopyToOutput`: `false` to skip the copy and lay the files out yourself; the package's
  files are then at `$(LeXtudioFonts_<Family>_Directory)` (for example `$(LeXtudioFonts_OpenMono_Directory)`).

## Sources and licences

The fonts are not stored in this repository. Each project file pins the upstream release
(`UpstreamRepository`, `UpstreamVersion`, `UpstreamAsset`) and the archive's SHA-256 (`UpstreamSha256`); `Directory.Build.targets` downloads it into `artifacts/downloads/`,
rejects it if the hash differs, and stages only the listed files, byte for byte, into the package.

All fonts are licensed under the SIL Open Font License 1.1. Every licence file ships beside the fonts
in the package and in the output, and must be kept with them.

- OpenMono / OpenMono Nerd: `OpenMono-1.002.zip` and `OpenMonoNerd-1.002.zip` from
  <https://github.com/anomalyco/openmono/releases/tag/v1.002>. Only the Normal width and the four
  upright/italic faces are taken. `OpenMonoNerd/licenses/` carries the 16 icon-set licences required by
  the Nerd Fonts patches.
- Maple Mono CN: the unhinted, non-Nerd `MapleMono-CN-unhinted.zip` from
  <https://github.com/subframe7536/maple-font/releases/tag/v7.9> (the pinned hash equals upstream's
  `MapleMono-CN-unhinted.sha256`); `LICENSE.txt` is the release's licence and copyright notice. Its CJK
  glyphs come from Resource Han Rounded, itself derived from Source Han Sans, so their licence notices
  are added from Resource Han Rounded `be90fee7a031c1297da5a260ccfb91756088d51c` and Source Han Sans
  `a4f7cf94edfb9d7ffbdfc4841de276358bd7e0f2` (they record the notice sources, not a claim that those
  commits built Maple 7.9). No Korean glyphs.
- Inter: `Inter-4.1.zip` from <https://github.com/rsms/inter/releases/tag/v4.1>. Only the four static TrueType faces in
  `extras/ttf/` are taken; the variable fonts and the other weights are left out.

The daily workflow moves these pins (see Publishing). By hand: run
`GITHUB_TOKEN=$(gh auth token) python3 eng/update-upstream.py update`, or edit `UpstreamVersion`,
`UpstreamSha256` and `Version` in the project file, and check the staged file list that `dotnet pack` prints.

## Versioning

Package version = upstream version (at least two parts) + a packaging revision: OpenMono 1.002 → 1.2.x,
Maple 7.9 → 7.9.x, Inter 4.1 → 4.1.x. A new upstream release resets the revision to 0; a new OpenAvalon.Runtime alone increments it.
Each package is versioned on its own.

## Publishing

`.github/workflows/publish.yml` runs daily (and on demand):

1. `eng/update-upstream.py update` moves each package to the newest stable upstream release (a non-draft,
   non-prerelease `v<number>` tag; the SHA-256 is GitHub's asset digest) and all of them to the newest
   OpenAvalon.Runtime on the lextudio feed, then commits that bump to `main` as `github-actions[bot]`.
2. `dotnet pack` downloads and verifies the fonts and builds the packages.
3. Each package version without a GitHub release is pushed to the lextudio feed and released as
   `<Family>-v<Version>` with the `.nupkg` attached.

A push to `main` that touches the packages runs steps 2 and 3 only.

The workflow's `GITHUB_TOKEN` must be able to read the OpenAvalon package it restores. Once, in
OpenAvalon.Runtime on
<https://github.com/orgs/lextudio/packages>: Package settings → Manage Actions access → add
`lextudio/fonts` (Read).

nuget.org gets the versions chosen for it, by hand from Windows with the signing certificate, after the OpenAvalon.Runtime
they depend on: `pwsh ./dist.publish2nugetdotorg.ps1 -Push` signs and pushes the packages of the current pins.

Locally, pass the feed credential in the environment:
`export NuGetPackageSourceCredentials_lextudio="Username=gh;Password=$(gh auth token)"`.
