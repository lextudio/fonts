# LeXtudio font packages

Content-only NuGet packages that put unmodified font files next to an application, under
`data/fonts/<Family>/` in the build and publish output. They carry no assembly and no dependency, so
they work with any font stack that loads fonts from a directory (for LibreWPF,
`ApplicationFonts.AddDirectory("data/fonts")`).

| Package | Family | Upstream version | Files |
|---|---|---|---|
| `LeXtudio.Fonts.OpenMono` | `OpenMono` | 1.001 | Regular, Bold, Italic, BoldItalic (Normal width) |
| `LeXtudio.Fonts.OpenMonoNerd` | `OpenMono Nerd` | 1.001 | Regular, Bold, Italic, BoldItalic |
| `LeXtudio.Fonts.MapleMonoCN` | `Maple Mono CN` | 7.9 | Regular, Bold, Italic, BoldItalic |

## Using them

```xml
<PackageReference Include="LeXtudio.Fonts.OpenMono" Version="1.1.0" />
```

MSBuild properties (set them in the consuming project):

- `LeXtudioFontsDirectory`: output subdirectory, default `data/fonts`.
- `LeXtudioFontsCopyToOutput`: `false` to skip the copy and lay the files out yourself; the package's
  files are then at `$(LeXtudioFonts_<Family>_Directory)` (for example `$(LeXtudioFonts_OpenMono_Directory)`).

## Sources and licences

The fonts are not stored in this repository. Each project file pins the upstream release archive (or
single file) by URL and SHA-256; `Directory.Build.targets` downloads it into `artifacts/downloads/`,
rejects it if the hash differs, and stages only the listed files, byte for byte, into the package.

All fonts are licensed under the SIL Open Font License 1.1. Every licence file ships beside the fonts
in the package and in the output, and must be kept with them.

- OpenMono / OpenMono Nerd: `OpenMono-1.001.zip` and `OpenMonoNerd-1.001.zip` from
  <https://github.com/anomalyco/openmono/releases/tag/v1.001>. Only the Normal width and the four
  upright/italic faces are taken. `OpenMonoNerd/licenses/` carries the 16 icon-set licences required by
  the Nerd Fonts patches.
- Maple Mono CN: the unhinted, non-Nerd `MapleMono-CN-unhinted.zip` from
  <https://github.com/subframe7536/maple-font/releases/tag/v7.9> (the pinned hash equals upstream's
  `MapleMono-CN-unhinted.sha256`); `LICENSE.txt` is the release's licence and copyright notice. Its CJK
  glyphs come from Resource Han Rounded, itself derived from Source Han Sans, so their licence notices
  are added from Resource Han Rounded `be90fee7a031c1297da5a260ccfb91756088d51c` and Source Han Sans
  `a4f7cf94edfb9d7ffbdfc4841de276358bd7e0f2` (they record the notice sources, not a claim that those
  commits built Maple 7.9). No Korean glyphs.

To move to a new upstream release, change the URL and SHA-256 in the project file, bump `Version`,
and check the staged file list that `dotnet pack` prints.

## Versioning and publishing

Package version = upstream version as `major.minor.revision` (OpenMono 1.001 → 1.1.x, Maple 7.9 →
7.9.x); bump the last part for packaging-only changes. Each package is versioned on its own.

`.github/workflows/publish.yml` packs every package and pushes it to the lextudio GitHub Packages
feed on a manual run or a `v*` tag; versions already on the feed are skipped.
