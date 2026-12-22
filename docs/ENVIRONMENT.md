# Environment (main development machine)

Facts about the machine this project is developed on, checked on 2026-12-21. Update them when they change.
`<overflow>` is the overflow drive, `<modding>` the folder that holds this checkout.

## Garry's Mod

| | |
|---|---|
| Steam library | `H:\SteamLibrary` (other libraries: `C:\Program Files (x86)\Steam`, `D:\SteamLibrary`, `F:\SteamLibrary`) |
| Steam client | `C:\Program Files (x86)\Steam`; depot manifests cached in its `depotcache\` |
| Branch | `public`, the default branch: the game is `gmod_win64.exe` in the install's root, build 27128702 |
| Depots | 4001 content (manifest 5543352901394791871), 4002 binaries (manifest 7548564378877286248) |
| Workshop | `<SteamLibrary>\steamapps\workshop\content\4000\<id>\*.gma`, 921 item folders; item versions in `...\workshop\appworkshop_4000.acf` |
| GPU | NVIDIA GeForce RTX 5090 (also an AMD integrated GPU: the Ryzen's Radeon, RDNA 2, two compute units, with Vulkan ray tracing; a test game renders on it with `VK_LOADER_DRIVERS_DISABLE=nv*`, [TESTING.md](TESTING.md#the-runtime-on-an-amd-gpu-and-its-shaders-bindings-adr-0428)) |

### Installs

| Install | State |
|---|---|
| `...\common\GarrysMod` (field) | Steam-managed. All depot files verified vanilla on 2026-10-27, except the user-config `garrysmod\cfg\autoexec.cfg`. Added by the user, as found then: DXVK `d3d9.dll` (used for non-RTX play), GModPatchTool's Chromium files including `vulkan-1.dll` and SwiftShader, Jolt physics, MMD Hotloader (`mmdhl_*`), Hammer++/hlmv++, VR DLLs, their add-ons in `garrysmod\addons`, `cfg\addonnomount.txt` with disabled Workshop items. Loader: 1.1.0, both files (`winmm.dll`, `wsock32.dll`), since 2026-12-13 (`native-loader\bootstrap-install.json`). The files, configs and journals of October's loaders are in `out\field-backups`. The user's `native-loader\config.json` allows the Workshop item 3829070317 and local test packages |
| `...\common\GarrysMod_PoC` | Vanilla copy of the public build for development, refreshed every day by steamcmd since 2026-12-17 ([ADR 0422](decisions/0422-the-poc-follows-the-public-build-every-day.md); before, the x86-64 build of 2026-11-12); see [TESTING.md](TESTING.md) |
| `...\common\GarrysMod_Main` | Vanilla copy of the default branch's game (`public`, build 25375506: depot 4001 manifest 2904029089870460835, depot 4002 manifest 8456439456790142762), made on 2026-12-02 from Steam's console downloads (`download_depot`) for the loader's work on the main branches ([ADR 0308](decisions/0308-the-loader-on-the-main-branches.md)); verified against those manifests, 2,902 files. Steam does not manage it (`steam_appid.txt` added). The game there is `gmod_win64.exe` in the copy's root |
| `GarrysMod_Dev` on the overflow drive (`<overflow>\nl\gmod\GarrysMod_Dev`) | Vanilla copy of the dev branch's game, refreshed every day by steamcmd since 2026-12-17 ([ADR 0417](decisions/0417-the-dev-branchs-test-copy-refreshed-every-day.md), `tools/steam/update_branch_copy.py`): its build, depots and manifests in `steamapps\branch-copy.json` and `steamapps\manifests`. First made on 2026-12-02 (build 27072695: depot 4001 manifest 2778894733808170608, depot 4002 manifest 9000239144122972045) from the files the user downloaded; the same layout as the default branch's. It was made without a `steam_appid.txt`, and a game started outside Steam then stops at a Steamworks error window ("No appID found"): the game writes that file at every start, but reads it first. It has one now (`4000`), and the copy tool and the launch tools (`make_vanilla_copy.py`, `poc_session.py`, `smoke_test.ps1`) write the file when a copy lacks it |
| `GarrysMod_X64` on the overflow drive (`<overflow>\nl\gmod\GarrysMod_X64`) | The PoC as it was until 2026-12-17: the x86-64 beta's build of 2026-11-12 (`bin\win64\gmod.exe`), for checks of that branch. Not refreshed |
| `...\common\GarrysMod_RTX_c` | The user replaced this with our implementation (2026-10-30). It is no longer a classic RTX baseline. Leave it and RTX_c_backups untouched |
| Repository `out\legacy-game` | Fresh isolated Xenthio legacy migration fixture: depot-verified stock files, pinned fixes aaefa35 and runtime nightly, seven launcher-style x64 patches. Provenance and hash snapshots in out/legacy-research; no game files committed |

## Toolchain

| Tool | Where / version |
|---|---|
| VS 2022 Build Tools | `C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools`, MSVC 14.44 (cl 19.44), Windows SDK 10.0.26100.0. `vswhere` lists no instance, so [`tools/lib/VsDevEnv.psm1`](../tools/lib/VsDevEnv.psm1.md) probes the folder |
| CMake / Ninja | Bundled with Build Tools: CMake 3.31.6, Ninja 1.12.1 (not on `PATH` outside the dev environment) |
| Python | 3.12 with `pefile`; tests need only the standard library |
| Other | git 2.56 with Git LFS 3.8 (its filters set in the system and user git config), GitHub CLI, .NET SDK, meson. SteamCMD in `<overflow>\nl\steamcmd`, logged in once by the user with an account of theirs that owns the game, for the daily refreshes of the dev copy and the PoC (ADRs 0417, 0422; their scheduled tasks run the tool's copy in `branch-copy-tool` there). The Workshop publisher's `gmpublish.exe` is the x86-64 copy's (`GarrysMod_X64\bin\win64`, the reviewed build `fd999f4f...` the Steam preflight fallback accepts), named in the main checkout's git-ignored `out\workshop\local.json`: the PoC's is the public build's since 2026-12-17. 7-Zip and Node 26. Not installed: DepotDownloader |
| Windows Defender | During M1 it blocked proxy builds and test hosts placed outside this repo folder (a sibling worktree, the system temp folder). Inside the repo's `out\` they run, so every build, worktree and test scratch file lives there (AGENTS.md rule 9) |

## Related local checkouts

None of these is needed to build the loader or the RTX package: what ships from them is in
`packages/` ([ADR 0033](decisions/0033-one-repository-package-inputs-in-git-lfs.md)). The parts were
imported from them once and have been changed here, file by file, since 2026-10-30
([packages/README.md](../packages/README.md#updating-a-part)).

| What | Where |
|---|---|
| The Remix runtime with this project's patches | This repository's `out\worktrees\r17\out\runtime-src`, with the Release build in `_CompRelease_x64`: the tree `runtime\build_runtime.ps1` builds. Never delete it |
| The Remix runtime fork (`sambow23/dxvk-remix-gmod`) | `<modding>\dxvk-remix-gmod`, a link to the clone on the backup drive; the tree above is a worktree of it. Its own checkout is on `gmod-1.6.1` with an unfinished merge: leave it alone. This project's changes are [runtime/patches](../runtime/README.md) on `gmod-numos3` `c6b48ed1`. Its worktree `.claude\worktrees\remix-i18n` is an old one, 4 commits over that base |
| The user's fork of the RTX fixes (`garrys-mod-rtx-remixed`, GPL-2.0), where `packages/fixes` came from | A clone on the backup drive since 2026-11-10. Tools and tests that read it take its folder from the environment variable `NL_FIXES_CLONE` |
| The user's add-ons that six parts came from | In `<modding>\ipg` there are still `!GMHLVK\Gmod-Model-Hotloader-with-Vulkan`, `!advanced_material_editor` and `!gmod_bullet_break_simulator`. `!advanced_bodygroup_tool`, `Gmod-Mmd-Motion-Importer` and `Remove_halo` are gone from there |
