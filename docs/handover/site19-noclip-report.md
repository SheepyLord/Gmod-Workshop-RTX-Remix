# Site 19 exterior noclip performance

> Status on landing (2026-12-21): the package of 2026-12-04, kept as a record. The Workshop item 3850506859 has had its
> textures in `.usdz` archives since 2026-12-05 ([usdz-textures-report.md](usdz-textures-report.md)) and has held a remake of
> the whole pack since 2026-12-08.

2026-12-04, Codex. The updated merged GMA is at `out/site19-combined/site19-gamma-final-complete-rtx.gma` with package ID `site19-complete-rtx`. An existing `allow.local` entry for that path works on the next launch. The archive is 4,401,584,902 bytes with SHA-256 `6126e38c5cb84483c78bb43a68504a2fd34a972e9ddc6b037a3713b3d887b7c9`. The previous merged archive is under `out/site19-noclip/qa/original-package`.

The earlier build could submit most of the facility when the camera left the BSP's visibility clusters. Restoring the engine and client frustum cullers and BSP-node culling improved nearby views, but a distant camera could still put the entire map in its frustum. The map add-on now restores those cullers and limits the draw distance to 4,096 Source units when the single-player noclip camera has no visibility cluster. This preserves free movement and limits the amount of distant geometry drawn from the void. Re-entering a valid cluster restores the previous culling settings and normal draw distance. The PAS profile stays active throughout.

The original merged GMA reproduced the slowdown with a 412.984 ms median and 449.133 ms 99th percentile at the near exterior point. The diagnostic session used cheats for instrumentation. The frustum-only diagnostic measured 415.820 ms median at the distant point. The updated package was tested on the RTX 5090 at 1080p with frame generation off. The player was in noclip with `sv_cheats=0` and `r_lockpvs=0` for every measurement.

| Updated package test | Median | 99th percentile |
| --- | ---: | ---: |
| Interior before leaving | 5.60 ms | 12.11 ms |
| Near exterior | 5.26 ms | 12.20 ms |
| Distant exterior | 2.89 ms | 7.80 ms |
| Just outside the wall | 10.45 ms | 18.52 ms |
| Interior after re-entry | 5.75 ms | 12.42 ms |

The log confirms that the normal 28,378-unit view and the original culling settings returned after re-entry. The PoC exited normally with zero Lua errors and its temporary deploy was removed. The measurements and captures are under `out/site19-noclip`, in `runtime-verification.json` and `qa/patched`. The archive passed all 15 member CRC checks and the loader manifest check. A comparison against the prior archive verified the map's autorun Lua was the only changed payload and preserved all 11,985 textures and their mips.
