# packages/glass

The glass system's part of the RTX package (G1, [ADR 0070](../../docs/decisions/0070-glass-overhaul.md)).
Stored here are the native module, the add-on's materials and its Remix mod (ADR 0550). **The materials** are made in this repository
by [`tools/glass`](../../tools/glass/materials.py.md), MIT, no picture of anybody else's: `materials/nlglass/*.vtf` (tag
textures, NOLOD) go into the add-on, `mods/nlglass_rtx` into `rtx-remix/mods`. To rebuild them:

```powershell
python tools/glass/textures.py --out <tmp>/mods/nlglass_rtx/textures
python tools/glass/materials.py --out <tmp>/mods/nlglass_rtx
python tools/glass/tags.py --out <tmp>/materials/nlglass
python -E -s tools/inputs.py import glass --root <tmp>/mods=mods --root <tmp>/materials=materials --prune
```

The tag of `crack` also stands in `rtx.decalTextures`, the picture `dust` in `rtx.particleTextures`
([`classic_remix_defaults.conf`](../runtime/layers/classic_remix_defaults.conf)). A new tag needs its line in the part's
arguments in `tools/workshop.json`.

**The module**: `bin/gmcl_nlglass_win64.dll`, built by `tools\build.ps1 -Config Release`
from [`glass/native`](../../glass/native/README.md) (this repository's code, MIT, with Jolt Physics from
[`third_party/jolt`](../../third_party/jolt/README.md), MIT, linked in) and imported, with the record of
what it was built from ([ADR 0126](../../docs/decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)), by:

```powershell
python tools\ci\repo_builds.py refresh glass/bin/gmcl_nlglass_win64.dll
```

`tools\check_repo.py` fails while its sources in `tools/ci/pins.json` `repository_builds` (`glass/native`,
Jolt, LZMA, the GMod and RTX Remix headers, the root CMake files) differ from that record. The present module (2026-12-24, SHA-256
`7485b3d2a8aedf3dad2cc5868f980352ce57389671e8e1f3c711f094fe296403`) has the loose glass that gives way and the tempered
sheets (ADR 0568), drawn through the path tracer's own interface; it accepts collision ranges from large maps and keeps the byte-string API for
older add-ons ([GL handover](../../docs/handover/glass-big-maps-report.md)).

The add-on itself is read from [`glass/addon`](../../glass/README.md) in this repository, as the companion
is, and deployed as `garrysmod/addons/nlglass` with the module in `garrysmod/lua/bin`
(`tools/workshop.json`, part `glass`). The add-on carries its MIT licence and those of Jolt and of the
RTX Remix header
(`nlglass/LICENSE`, `nlglass/licenses/jolt/LICENSE`, `nlglass/licenses/remix/LICENSE`). Refresh the module whenever one of its sources
changes; the check says when.
