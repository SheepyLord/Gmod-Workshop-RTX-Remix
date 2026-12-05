# RTX map reloads with stock Nova

The user asked to resolve the Poolrooms and gm_construct RTX reload false positives in the add-ons.
The branch is `codex/rtx-nova-compatibility`, based on `8332eef8`. Both reload actions are now in the
**RTX Remix** menu on the spawn menu's menu bar. Each action calls the map remaster's shutdown and boot
code. A named timer leaves one pending start when the action is selected twice before the remaster loads.
[ADR 0342](../decisions/0342-reload-map-remasters-from-the-menu-bar.md).

## Candidate packages

| Package | Version | Candidate archive |
| --- | --- | --- |
| Main RTX package, including Poolrooms | `0.0.0-dev.20261205075400+9f54ee32` | `gmod-rtx-remix-0.0.0-dev.20261205075400_9f54ee32.gma` |
| Standalone gm_construct RTX | `0.0.0-dev.202612050753+e8c51a07` | `gm-construct-rtx-menu.gma` |

The archives are in `<repo>/out/nr/releases`. `nlctl` validated both. Each archive comparison found two
changed Lua files plus the manifest. The standalone candidate also describes the menu in its Workshop
metadata. The [gm_construct source patch](gm-construct-rtx-menu-reload.patch) applies at the add-on root
of the published `0.0.0-dev.202611100959+1ceffe81` package. Applying it and normalizing the Lua files to
LF reproduces the candidate's two changed files byte for byte. Carry the edits into the standalone item's
generator for its next regenerated build. Both Workshop items need the updated archives for the paired fix.

## Dedicated server and client

The loopback server ran stock Nova Defender 1.12.0 with its verification enabled and `sv_allowcslua 0`.
The separate RTX client used the candidate packages, with ReShade disabled. The gm_construct candidate
was loaded from the disposable client's Workshop library. The map under test had its real GMod menu option
selected twice. The checks observed shutdown, one pending start, and a successful rebuild.

| Map | Lights before and after reload | Stock Nova verification | Detections |
| --- | --- | --- | --- |
| `gm_construct` | 107 and 107 | Passed | 0 |
| `gm_poolrooms` | 116 and 116 | Passed | 0 |

The client registered neither legacy reload command on either map. The server-provided ordinary test
command remained visible in the registry. Each RTX payload loaded 63 scripts with zero Lua errors and both
clients quit normally. Both validated release archives, the archive comparison, and per-map evidence are
under `<repo>/out/nr`.
Repo conventions, the package input index, and all 18 focused bootstrap and diagnostics tests passed.
