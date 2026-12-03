# test_ci_tools.py

VR-Q checks that OpenVR is included in default downloads now that the VR part ships, retaining
the opt-in staged-pin test on a synthetic future entry. Collectors remain driven by pins.json.

`python -m unittest discover -s tools/tests -p test_ci_tools.py -v` tests the package workflow's helpers
in [`tools/ci`](../ci/README.md) (R16): a fetched file checked against its pins (written only when it
matches; the `contains` hashes recorded; another hash refused), a file taken out of a pinned archive (the
archive's hash checked first), the runtime's install folder laid out as the runtime part (every shipped
file, `d3d9.dll` recorded as compiled from `runtime/base.json`'s commit, a missing binary or a folder
without `d3d9.dll` refused), this repository's modules collected with their source, and the cache keys
(stable, different per build, line-ending independent, exit 2 for an unknown build); the keys are the runtime's, the modules', the Hotloader's and, for the active ragdolls' module of ADR 0303, `delirium`).

The runtime fixture checks all 41 NUMOS compute passes and the complete list of night data and notices
against the package index. It checks the collected bytes and exercises missing passes, data and notices,
an extra tagged pass and a mismatch in either the CI repository or the commit for NUMOS.

**The RTX fixes' recorded trees (R19).** `pins.json`'s `fixes` section records object ids, not a
commit: `patched_tree` (`source`, `public`, `premake5.lua`) and `rtxwater_tree` (`source/rtx_water`),
40 hex digits each; every patch it lists is a file under `packages/fixes/licenses`, the water patches
touch only `source/rtx_water`, and `build_modules.ps1` uses `write-tree` and these keys, never
`patched_commit`. When this machine has a clone of the fixes with the pinned commits (`NL_FIXES_CLONE`,
or `garrys-mod-rtx-remixed` beside this checkout or beside the main checkout of a worktree), the test
replays the script's index steps in a `git clone --shared` scratch clone (the fixes clone is only read,
though git may refresh the time of a pack file there when `write-tree` finds an object it already has):
the first eighteen patches give the recorded `bind-cache` source tree before the nineteenth,
`hook-entry`, is applied, and the first nineteen give `hook-entry`'s before the twentieth, `bind-pins`.
The full series gives `patched_tree`, and RTX Water's commit and its patches give `rtxwater_tree`.
Otherwise that test is a reported skip.

No network: downloads are replaced or read from a local folder. Scratch under `out\tmp`, removed
afterwards. Exit 0 when all pass, 1 otherwise.

VR-V1-A also checks staged download selection (OpenVR skipped by default, explicitly selectable
without a package part), rejection of unknown pin names, and rejection of a correct hash with a
wrong pinned size.

The module cache test enumerates the X and classic helper patches, child-repository patches, export definitions and generator. Patch replay also verifies the twentieth source tree before applying engine-lines.

The module-cache test also requires both optional module patch chains in the digest. Water and the debug build share the checked Water tree containing the native open check.
