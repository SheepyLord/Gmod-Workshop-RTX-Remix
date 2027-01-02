<div align="center">

# RTX Remix for Garry's Mod

**Path tracing rendering for 64-bit Garry's Mod via workshop distribution**<br>
This project aims to implement RTX-Remix installation via Steam Workshop and delivers lots of compatibility and optimization changes to make it more accessible.

[![Build](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/workflows/build.yml)
[![Steam Workshop](https://img.shields.io/badge/Steam%20Workshop-3829070317-1b2838?logo=steam)](https://steamcommunity.com/sharedfiles/filedetails/?id=3829070317)
[![Platform](https://img.shields.io/badge/platform-Windows%20x64-0078d4)](#requirements)
[![License](https://img.shields.io/badge/license-MIT-2ea44f)](LICENSE)

![A tiled pool corridor in Garry's Mod, path traced with RTX Remix](https://raw.githubusercontent.com/SheepyLord/Gmod-Workshop-RTX-Remix/fc50983093affd89ac33b30546706c2a176419fe/companion/nativeloader/materials/nativeloader/guide/rtx_on.jpg)

[Features](#features) · [Requirements](#requirements) · [Installation](#installation) ·
[Troubleshooting](#troubleshooting) · [FAQ](#faq) · [Download](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/latest)

</div>

## About

[RTX Remix](https://www.nvidia.com/en-us/geforce/rtx-remix/) adds path tracing to older DirectX 8
and 9 games. This project brings it to Garry's Mod without changing the game itself. The loader, two files in `bin\win64` (`winmm.dll` and `wsock32.dll`), goes into the game folder, and you subscribe to the RTX package on the Steam
Workshop. When the game starts, the loader installs the package (or updates it) and starts RTX Remix
before the game sets up its graphics.

The loader never writes to Steam's own files. Game updates and **Verify
integrity of game files** does not remove the loader. If you want plain Garry's Mod back, you turn RTX off with one setting or
delete the loader's two files.

## Features

**Easy instllation and uninstallation and live update**

- Two files in the game folder. Everything else, loader updates included, is distributed through the Steam Workshop.
- Steam's files are never touched, so game updates and file verification still works.
- Easy to switch off. A setting turns RTX off; the `-nonativeloader` launch option starts one session without RTX, the RTX add-ons standing down by themselves.
- Your own files, data and settings are safe. It works like a normal Workshop addon. The game settings it changes for RTX are put back when you turn RTX off in `config.json` or unsubscribe.
- If you used RTXLauncher before, you can install into the same folder. This project is compatiable to all other binary modules.

**Ready to play**

- An **RTX Remix** tab in the spawn menu holds every RTX setting. It has a *Start here* page and a
  guide you can read in the game, in seven languages: English, French, Japanese, Korean, Russian,
  Simplified Chinese and Traditional Chinese.
- Settings adjust automatically based on graphics card. The loader reads the card's model and video
  memory and picks a high, medium or low performance tier. It also sizes RAM use to your available RAM.
- A fine-tuned sky with the sun, moon and stars, moon phases and eclipses, and twelve weather presets that
  blend into one another. Time passes by default, with a full day every twenty minutes.
- Realistic glass, water and blood decals. 
- Add-ons that use particles and decals, such as Physics Blood, render correctly.
- Multiplayer works natively, including on servers that set `sv_allowcslua 0`, without `-insecure`. RTX-Remix will still work.
- RTX sessions can use your ReShade effects and presets. The performance cost depends on the effects you enable.
- Upscaling and frame generation support.
- Imported characters (Model Hotloader) fall and come to rest like real bodies, and shots tear holes in their clothing. You can turn either off.
- Imported characters are alive: they breathe, look at you, feel what happens to them, use their hands and have a voice
  and a temper of their own (EEER, built in). Most of the time they are simply calm.
- Hit, pushed or lifted, an imported NPC staggers, catches itself, falls and gets up by itself (the Dynamic Active
  Ragdoll). Ragdolls can drown when their face is under water, and you can save them.
- Water that answers: every hand, foot and falling body throws its own splash, whoever comes out is wet up to where the
  water stood, drips and dries, and things ride the waves.
- Sunlight draws a moving net of light on everything under water, and a dive has shafts of sun and a distance that
  dissolves in the colour of your own water. Splashes leave foam and rings, and shores are wet.
- Glass that breaks: windows of maps and your own panes crack, shatter and pour like window, tempered and wired glass,
  and what lies on the floor gives way to feet, crates and bullets.
- Sounds of their own: imported characters breathe, laugh, cry out and fall audibly, and water and glass sound by size
  and speed.
- Every one of these effects can be turned down or off: spawn menu > **RTX Remix** > *Start here* > **New effects**.
- RTX content are also distributed via Workshop items, such as the PBR materials for characters and maps. 

**Additional Tools that come with the RTX package**
Model Hotloader, Advanced Material Editor, Advanced Bodygroup Tool, Procedural Bodygroup Destruction,
Character Motion Importer, Dynamic Toolgun Screen and Blood Overhaul RTX.

## Requirements

| Item | Requirement |
|---|---|
| **System** | Windows 11, 64-bit |
| **Game** | Garry's Mod on Steam, the 64-bit game: the default branch (`gmod_win64.exe`) or the **x86-64** beta |
| **CPU** | Intel Core i5-10600K / AMD Ryzen 5 5600X |
| **Graphics card** | NVIDIA GeForce RTX 3060 8 GB Laptop GPU / AMD Radeon RX 6700 XT 12 GB, or newer |
| **Video memory** | 8 GB at least; 16 GB or more recommended. Smaller cards run on the low performance tier. |
| **System memory** | 16 GB at least; 32 GB recommended |
| **Disk space** | About 5 GB: the Workshop download (about 2.3 GB), the copy that the loader installs into the game folder (about 2.3 GB) and, after an update, the previous version of the files that changed (0.1 GB for the renderer) |

- **Extra Workshop enhancements.** With loader 1.1.1 and the matching RTX package, supported
  textures and packed character data are read directly from Steam's downloads. Keep those files
  in place. The first check of a large collection can take several minutes. In a map,
  `nativeloader_status` shows the number and size of files the game reads directly.
  The main RTX package still needs the space listed above.
- The **RTX Remix** tab of the main menu's Problems window compares your computer with these requirements. Below them,
  it warns that the hardware is not supported and that RTX Remix is expected to break, and the main menu's warning
  sign counts that warning until you dismiss it.
- DLSS, DLSS Frame Generation and Reflex need an NVIDIA card. DLSS Frame Generation needs an RTX 40
  series or newer. Multi-frame generation (3x, 4x) needs an RTX 50 series. Other cards can choose FSR 3
  frame generation. It is young: if the game crashes with it, turn it off and tell us.
- On AMD and Intel cards RTX Remix starts with TAA-U. You can choose FSR or XeSS under *Remix settings* in
  the **RTX Remix** tab. Radeon support is young too: Radeon owners reported a crash and a grey picture, and
  both were fixed in November and December 2026, but we could check the picture only on a Ryzen's integrated
  graphics. We know of no test on an Arc card.
- Integrated graphics are not recommended. In one test, the integrated Radeon graphics of a Ryzen
  processor lost the GPU about a minute into a session. 
- Not supported: 32-bit Garry's Mod
- **Linux:** the game runs RTX through Proton 11 or newer with an NVIDIA RTX card. It needs launch options:
  see [Linux (Proton)](#linux-proton).

## Installation
1. Close Garry's Mod.
2. Download `gmod-native-loader-<version>.zip` from the
   [latest release](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/latest). You
   only need the `-symbols` zip if you are looking into a crash.
3. Extract the zip into your Garry's Mod folder, the one that contains `gmod.exe`. To find it,
   right-click Garry's Mod in Steam and choose **Manage → Browse local files**. A typical path is
   `C:\Program Files (x86)\Steam\steamapps\common\GarrysMod`. If Windows asks whether to merge the
   folders, say yes. This adds `bin\win64\winmm.dll`, `bin\win64\wsock32.dll` and `native-loader\config.json`.
4. Subscribe to the [RTX Remix package](https://steamcommunity.com/sharedfiles/filedetails/?id=3829070317)
   on the Steam Workshop (about 2.3 GB to download).
5. Start the 64-bit game: on the default branch (**Properties → Betas**, Beta Participation **None**) that is
   `gmod_win64.exe` in your Garry's Mod folder. On the **x86-64** beta, start the game as before.
6. The first start after a download, or after an update of the package, unpacks it (about 2.3 GB). That takes a minute
   or more, and the loader's window shows the progress until the game opens.

> [!NOTE]
> **Moving from the x86-64 beta?** Loader 0.16.0's update window says to replace `winmm.dll` only; the default branch
> needs **both** files. Close the game, copy `winmm.dll` and `wsock32.dll` from the zip into `bin\win64` (keep your
> `native-loader\config.json`), set Beta Participation to **None** and start `gmod_win64.exe`.

> [!IMPORTANT]
> If `bin\win64` already has a `winmm.dll` or `wsock32.dll` from another mod, keep a copy before you extract the
> zip, because this one replaces it. Put the copy back if you remove the loader later.

> [!NOTE]
> **Coming from RTXLauncher?** You can install into a folder that RTXLauncher set up. The loader
> recognises the old RTX Remix setup and backs up the files that it replaces in
> `native-loader\backup\legacy`. Your `user.conf`, your own Remix mods and your data stay as they are.
> If the loader finds changes to Steam's files that it cannot undo safely, it leaves them alone and
> says so in its log. Verifying the game files in Steam fixes them.

### Linux (Proton)

The Windows version of Garry's Mod runs RTX Remix through Proton. We tested it on 10 December 2026, with Proton 11.0, an
NVIDIA RTX card (an RTX 4090 Laptop GPU) and NVIDIA's own driver. The package has changed since then, and the newest
version has not run on Linux yet. Please tell us in
[issue 48](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/48) how it runs for you.

1. In Steam, right-click Garry's Mod, choose **Properties → Compatibility** and force Proton 11.0 or newer. Older
   versions lack a Windows library that the RTX package needs.
2. Install the loader (1.1.0 or newer) and subscribe to the package as above. `winmm.dll` and `wsock32.dll` belong in
   `bin\win64` only. With a package older than 2026-12-22 the game closes while the first map loads.
3. Set the launch options (**Properties → General**) to:

   ```
   WINEDLLOVERRIDES="winmm,wsock32=n,b" %command%
   ```

   Both names are needed. Without them Proton uses its own `winmm.dll` and `wsock32.dll`, and the loader never starts.

What is different under Proton:

- There is no DLSS frame generation, because NVIDIA does not offer Reflex there. DLSS upscaling works, and FSR 3 frame
  generation worked in our test.
- There is no Neural Radiance Cache. RTX Remix uses its other method for indirect light.
- Model packages you export are not compressed, so they are larger. They open on Windows, and packages from Windows
  open under Proton.
- AMD cards are not tested. The Steam Deck is too slow for path tracing.

The player guide has more, such as display scaling and logs: [README-native-loader.txt](dist/README-native-loader.txt).

## Using it in the game

- Open the spawn menu (**Q**) and go to the **RTX Remix** tab. *Start here* shows which performance
  tier you got and why. *Remix settings* holds the options people change most, such as frame
  generation.
- The guide opens by itself the first time. To open it again, type `nativeloader_guide` in the
  console.
- Press **Alt+X** for RTX Remix's own menu. Settings that you save there win over the package's
  defaults.
- Press **Home** or your configured ReShade shortcut to open its overlay.
- With RTX on, the game runs as a borderless window that covers your main screen, because exclusive
  fullscreen crashes the RTX Remix runtime. For another size, add `-w <width> -h <height>` to the
  game's launch options.

![The RTX Remix menu (Alt+X) in Garry's Mod](companion/nativeloader/materials/nativeloader/guide/remix_menu.jpg)

## Settings

The loader reads `native-loader\config.json` in your Garry's Mod folder. The file that comes with the
release allows the RTX package and needs no changes:

```json
{ "schema": 1, "allow": { "workshop": ["3829070317"] } }
```

| To | Add |
|---|---|
| Turn RTX off without uninstalling | `"remix": { "enabled": false }` |
| Turn the loader off entirely | `"enabled": false` |
| Pick the performance tier yourself | `"remix": { "performance_tier": "low" }` (`"auto"`, `"high"`, `"medium"` or `"low"`) |
| Pick the memory profile yourself | `"remix": { "memory_profile": "minimum" }` (`"minimum"`, `"recommended"` or `"high"`) |
| Turn off ReShade in RTX sessions | `"remix": { "reshade": "off" }` |
| Capture a GPU crash dump on the next start | `"diagnostics": { "gpu_crash_dumps": "next_start" }` |
| Stop recording the memory history | `"diagnostics": { "memory_telemetry": "off" }` |
| Load only the packages on the allow list | `"subscribed_content": false` inside `"allow"` |

For example, to force the low performance tier:

```json
{ "schema": 1, "allow": { "workshop": ["3829070317"] }, "remix": { "performance_tier": "low" } }
```

To change RTX Remix's own settings, edit `dxvk.conf`, `rtx.conf` or `user.conf` in the Garry's Mod
folder. They win over the package's files. The player guide in the release,
[README-native-loader.txt](dist/README-native-loader.txt), explains every option.

## Updating

- **The RTX package** updates through the Steam Workshop. Steam downloads the new version, and the
  loader installs it the next time Garry's Mod starts.
- **The loader** updates itself through the Workshop from 1.0.4 on: the RTX package brings the new release, a box in
  the main menu says what is new, and it is installed when you close the game. If the new one fails to start twice,
  the previous one comes back. **Don't install** in that box keeps your loader. Clear **Install loader updates
  automatically** there and it asks each time. GitHub is contacted only when you click **Check for a loader
  update**. Loader 0.16.0 and older cannot do this: install the latest release by hand once (copy both DLLs into
  `bin\win64`, keep your `native-loader\config.json`).

## Uninstalling

1. Unsubscribe from the RTX Remix package, then start Garry's Mod once from Steam. The loader removes
   every file that it installed and puts back any of your own files that it had moved aside.
2. Delete `bin\win64\winmm.dll` and `bin\win64\wsock32.dll`. The next start is plain Garry's Mod.
3. If you like, delete the `native-loader` folder too. It holds your settings, logs and backups,
   including copies of package files that you had edited (`native-loader\backup\edits`).

**If you already deleted the loader** while RTX Remix was installed, its files stay in the game: without the loader
it can neither start nor remove itself. In a single-player game it usually removes itself at the first map and tells
you to restart; when it cannot, a window at the first map says what to do. Either:

- **Put the loader back (recommended):** copy `winmm.dll` and `wsock32.dll` from the
  [latest release](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/latest) into `GarrysMod\bin\win64`,
  then follow steps 1 and 2 above (unsubscribe, start once, quit, delete both files). Or stay subscribed and RTX
  works again.
- **Or remove it by hand**, with Garry's Mod closed (the window lists exactly what your game has):
  - from `GarrysMod\garrysmod\addons`: `!advanced_material_editor`, `!gmod_bullet_break_simulator`,
    `advanced_bodygroup_tool`, `gm_poolrooms_rtx`, `GMod-Seamless-Portals-Remix`, `mmd_hotloader`, `mmd_vmd_npc`,
    `mount-hl2rtx`, `nativeloader`, `niknaks`, `nlaudio`, `nlblood`, `nldynamic_toolgun_screen`, `nlglass`,
    `nlloadaccel`, `nlsounds`, `nlvr`, `remixbinary`, `Remove_halo`, `rtx_agent`, `rtx_debug`, `rtx_water`;
  - from `GarrysMod\garrysmod\lua\bin`: `gmcl_advmat_rtx_bridge_win64.dll`, `gmcl_mmdhl_win64.dll`,
    `gmcl_nlaudio_win64.dll`, `gmcl_nlengineguard_win64.dll`, `gmcl_nlfsaccel_win64.dll`, `gmcl_nlglass_win64.dll`,
    `gmcl_nlvr_win64.dll`, `gmcl_rtxdebug_win64.dll`, `gmcl_rtxdebugMain_win64.dll`, `gmcl_RTXFixesBinary_win64.dll`,
    `gmcl_RTXFixesBinaryMain_win64.dll`, `gmcl_rtxwater_win64.dll`, `gmcl_rtxwaterMain_win64.dll`,
    `gmsv_mmdhl_win64.dll`, `gmsv_nlengineguard_win64.dll`, `gmsv_nlfsaccel_win64.dll`, `gmsv_nlrtxclient_win64.dll`,
    `DirectML.dll`, `lib_coacd.dll`, `mmdhl_runtime_win64.dll`, `mmdhl_worker.exe`, `mmdhl-native-release.json`,
    `onnxruntime.dll`, `openvr_api.dll`, `rtx_surface_gpu.dll`, `rtx_surface_gpu.onnx`, `rtx-surface-gpu-LICENSE.txt`,
    `rtx-surface-gpu-NOTICE.txt`, and any other file that window lists;
  - from `GarrysMod\rtx-remix\mods`: `!hl2_pbr_rtx_shipped_2k` (0.7 GB), `~gmod_topbr`, `base_mod`, `Emissives`,
    `gm_poolrooms_rtx`, `mmdhl_pbr_linlong`, `nativeloader_ui`, `nl_blood_overhaul_rtx`, `nlglass_rtx`, `rtx_water`;
    `GarrysMod\garrysmod\data\remix_map_configs`, `GarrysMod\garrysmod\addons\nlfluid` and
    `GarrysMod\garrysmod\lua\bin\gmcl_nlfluid_win64.dll`;
  - last, `GarrysMod\native-loader`. Its `backup` folder holds your own files the loader had moved aside: take back
    what you need first.
  - If something still looks different after a restart (no 3D skybox, flat lighting), run `r_3dsky 1` and
    `mat_specular 1` in the console.

To play one session without RTX, without uninstalling or moving anything, add `-nonativeloader` to the game's launch
options (or create the empty file `GarrysMod\native-loader\disable`). The loader then does nothing, and the RTX
package's add-ons stand down by themselves: no RTX menus, tools, entities, settings changes or modules (RTX map
packs do the same once each is updated for it). Take the option out to have RTX again. A few textures the RTX fixes carry
over the game's own stay mounted in such a start (the painted skybox, water seen from below); to leave the package
out completely, set `"remix": { "enabled": false }` in `native-loader\config.json` instead.

## Troubleshooting

| Problem | Solution |
|---|---|
| The game crashes or closes when RTX starts | Check that your graphics card supports hardware ray tracing (see [Requirements](#requirements)). Start once with `-nonativeloader` to confirm that the game itself runs, then read the message that appears after the crash. |
| RTX does not start and there is no `native-loader\logs` folder | The loader never ran. Check that `winmm.dll` and `wsock32.dll` are both in `bin\win64`, not in the main game folder, and that you start the 64-bit game. On Linux, check the [launch options](#linux-proton) too: both names must be in them. |
| Low frame rate, stutter, or the card runs out of video memory | Set a lower performance tier in `config.json`, lower the resolution, or try frame generation. The guide's *Performance and memory* page covers 8 GB cards and PCs with 16 GB of RAM. |
| The window says "Not Responding" while a big map loads | The game is still working. Mounting hundreds of add-ons or loading a large map can take minutes. Since loader 0.12.1, Windows no longer marks the window during these loads. |
| My ReShade presets don't appear with RTX | RTX uses the package’s Vulkan layer and keeps its own settings in `native-loader\reshade`. Loader 1.1.1 checks `bin\win64\ReShade.ini` and, for a game launched from the root, `ReShade.ini` beside the executable. On 1.1.0, launch again after reaching the main menu if the file is only in the root. Check `KeyOverlay` in the RTX copy and run `nativeloader_status` in the console. |
| A package from the Workshop doesn't load | Content packages (Remix mods and Lua add-ons) load from any item that you subscribed to. Since loader 0.14.0 they never load from an item that only a server made the game download. A package that contains native code is skipped until you add its Workshop ID to `"allow"`. Only do that for authors you trust. |

**Reporting a problem:** open a
[bug report](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/new?template=bug_report.yml). The form
asks for the steps, a screenshot or video, the **RTX Remix diagnostics** from the main menu (the **Copy diagnostics**
button at the bottom right) and the logs: after a crash, the folder in `native-loader\logs\sessions` that the message
names; otherwise `native-loader\logs\loader.log` and `rtx-remix\logs\remix-dxvk.log`.

## FAQ

**Does it modify Garry's Mod's files?** No. Steam's files stay exactly as Steam installed them. The
one exception is moving over from RTXLauncher. There, old changes to Steam's files are put back to
the verified originals, and the replaced versions are archived first.

**Is anything sent over the internet?** Three things, and you can say no to each. RTX Remix sends crash reports and usage data to NVIDIA only if you allow it: both are off (**Alt+X > Permissions**), and after a crash it asks. Model Hotloader sends the names in a model you import to Google Translate, unless you clear that box in the import window. The loader asks GitHub for a new version when you click **Check for a loader update**. Otherwise logs, crash dumps and the memory history stay on your PC. Steam handles the Workshop download itself.

**Can a Workshop item run code on my PC through the loader?** Only the items listed under `"allow"`
in `config.json` may install or run native code, and by default that is only the RTX package. Other
subscribed items may only bring RTX content: Remix mods and Lua add-ons. The loader checks every
file against its SHA-256 hash when it installs it.

**Does it work in multiplayer?** Yes, including on servers that block client Lua
(`sv_allowcslua 0`). Server-side tools still need the matching add-on on the server. Some servers
forbid Remix or ReShade, so check each server's rules.

**Can I go back to the normal Garry's Mod?** Yes. For one session, add `-nonativeloader` to the launch options: the
loader does nothing and the RTX package's add-ons stand down. To play without RTX for longer, turn it off in
`config.json` (`"remix": { "enabled": false }`). To go back for good, [uninstall](#uninstalling) the loader.

## How it works

```
GarrysMod\bin\win64\winmm.dll, wsock32.dll   installed once; Windows loads one of them into the game at start-up
   │
   ├─ finds the packages: the RTX package on the allow list, RTX content from other subscriptions
   ├─ installs their files: the RTX Remix runtime, the RTX fixes, the tools and add-ons
   ├─ checks every file, keeps a journal, and backs up anything that it replaces
   ├─ starts the RTX Remix runtime before the game creates its renderer
   └─ hands over to the game. With RTX off, it loads nothing and the game runs as usual.
```

The loader stands in for a Windows DLL the game loads early (`winmm.dll` on the x86-64 beta, `wsock32.dll` on the
default branch) and forwards every call to the real one, which is how it can run before the game engine does. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) describes
the start-up sequence step by step.

## For developers

This repository holds the loader (C++20), the in-game companion (Lua), the glass system, this
project's patches to the RTX Remix runtime, and every input that the RTX package is built from but its recordings.

**Building** needs Windows with the Visual Studio 2022 Build Tools (MSVC x64, which brings CMake and
Ninja), Python 3.10 or newer, and Git LFS for the package inputs. LuaJIT is optional; it runs the
Lua tests.

```powershell
tools\test.ps1 -Config Release   # conventions, Python and Lua tests, C++ build and CTest
tools\workflow.ps1               # what CI runs: the checks, then the release bundle in out\dist
```

**Contributing:** read [AGENTS.md](AGENTS.md) first. It holds the rules that every change follows:
what may be committed, which documentation each change needs, and how the Workshop item is
published.

| Path | Contents |
|---|---|
| [`loader/`](loader/) | The loader: the core library, the `winmm.dll` and `wsock32.dll` proxies, the `nlctl` command-line tool and the tests |
| [`companion/`](companion/README.md) | The in-game RTX Remix tab, the guide, the sky and weather, and the translations |
| [`glass/`](glass/README.md) | The glass system: the Lua add-on and the Jolt Physics module |
| [`runtime/`](runtime/README.md) | This project's patches to the RTX Remix runtime, and the script that rebuilds it |
| [`packages/`](packages/README.md) | The inputs of the RTX package's parts, each with its licence |
| [`tools/`](tools/) | Build, test, packaging and maintenance scripts, each documented in a file beside it |
| [`skills/`](skills/README.md) | Agent skills: AI PBR materials for characters and maps, and Workshop content packs |
| [`docs/`](docs/) | Architecture, package format, on-disk layout, testing, research and design decisions |

| Document | What it covers |
|---|---|
| [Architecture](docs/ARCHITECTURE.md) | The start-up sequence, the components and the data flow |
| [Components](docs/COMPONENTS.md) | Every component and script, with its status |
| [Package format](docs/PACKAGE_FORMAT.md) | What a package `.gma` contains |
| [On-disk layout](docs/ON_DISK_LAYOUT.md) | What the loader writes into the game folder |
| [Testing](docs/TESTING.md) | The test levels and the release QA protocol |
| [Design decisions](docs/decisions/README.md) | Why the project is built the way it is |
| [Roadmap](docs/ROADMAP.md) and [changelog](CHANGELOG.md) | Where the project stands and what changed |

## Credits

- [NVIDIA RTX Remix](https://github.com/NVIDIAGameWorks/rtx-remix), through the Garry's Mod fork of
  its runtime, [sambow23/dxvk-remix-gmod](https://github.com/sambow23/dxvk-remix-gmod)
- The RTX fixes for Garry's Mod, from Xenthio's
  [garrys-mod-rtx-remixed](https://github.com/Xenthio/garrys-mod-rtx-remixed), and
  [RTXLauncher](https://github.com/Xenthio/RTXLauncher), the setup that this project replaces
- [Delirium Physics](https://github.com/ronokopl/delirium-physics-no-game), the engine that keeps active ragdolls on
  their feet, under the GNU General Public License version 3
- Crunchy's [2022 Blood Overhaul](https://steamcommunity.com/sharedfiles/filedetails/?id=2683396098),
  whose textures and the PBR made from them ship in the package with the author's permission
- Sky and clouds: [NUMOS](https://github.com/Kim2091/numos-sky) by Kim2091 (Sparkles), the library the Enhanced
  sky draws with, under the Apache License 2.0
- [Jolt Physics](https://github.com/jrouwe/JoltPhysics) by Jorrit Rouwe,
  [ReShade](https://reshade.me) by crosire, the LZMA SDK by Igor Pavlov, and the Garry's Mod headers
  from [garrysmod_common](https://github.com/danielga/garrysmod_common)

## License

This project's own code is released under the [MIT License](LICENSE). The RTX Remix runtime,
NVIDIA's components and every other bundled part keep their own licences, which sit beside each part
in [`packages/`](packages/README.md) and [`third_party/`](third_party/). The RTX fixes are licensed
under GPL-2.0, and the module that moves active ragdolls, built from Delirium Physics, under GPL-3.0-only
([its page](packages/delirium-physics/README.md)). Blood Overhaul's textures and the PBR made from them remain their author's and are not
under the MIT licence. Neither are the package's recordings (the part [`sounds`](packages/sounds/README.md)):
they may be used as part of the package only.

NVIDIA, RTX, RTX Remix, DLSS and Reflex are trademarks of NVIDIA Corporation. Garry's Mod is a
trademark of Facepunch Studios, and Steam is a trademark of Valve Corporation. This is an independent
community project. NVIDIA, Facepunch Studios and Valve are not affiliated with it and do not endorse
it.
