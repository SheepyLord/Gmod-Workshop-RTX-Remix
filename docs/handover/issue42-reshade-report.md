# ReShade in RTX sessions on the main branch (GitHub issue 42, 2026-12-18)

GitHub issue 42, "ReShade stops working after installing RTX Remix": on Garry's Mod's main branch (the report's
diagnostics: game `2026.12.03 · main`, loader 1.1.0, Windows 11, RTX 5060), ReShade 6.7.3, 6.8.0 and 6.9.0 worked
until the RTX package was installed; then Home no longer opened ReShade. The user chose "Package now, loader later":
the decision is [ADR 0424](../decisions/0424-reshade-beside-gmod-win64-exe-in-rtx-sessions.md).

## What ReShade does under RTX

ADR 0028: in an RTX session the Direct3D 9 ReShade never loads (the runtime is the game's `d3d9.dll`); the package
carries ReShade 6.8.0 as a Vulkan layer on the runtime's output, with RTX sessions' own settings in
`native-loader\reshade`, made the first time from the game's ReShade. With `remix.reshade` `"auto"` (the default) the
loader turns it on when the game has a ReShade, `bin\win64\ReShade.ini`, or RTX sessions already have settings.

## The cause

On the default, prerelease and dev branches the game is `<root>\gmod_win64.exe`, and ReShade's setup puts its files
beside it, in the game's root. Every released loader reads the game's ReShade only in `bin\win64`
(`loader/core/include/nl/reshade.h` `kGameFolder`, `reshade.cpp` `probe`), the folder of the x86-64 branch's
`bin\win64\gmod.exe`, so it never found the player's ReShade and RTX sessions ran without one.

## Reproduced

In the PoC (a copy of the public build 27128702) with the live package `0.0.0-dev.20261218194956+43c45afa` and loader
1.1.0, one RTX start each (`out/tmp/merge_ingame_1217.py`, the files removed afterwards):

| Game's ReShade | `activation.reshade` | ReShade in the game |
|---|---|---|
| `ReShade.ini` and a preset beside `gmod_win64.exe` (the reporter's) | `"off"`: "neither the game has a ReShade (bin/win64/ReShade.ini) nor RTX sessions have ReShade settings" | not loaded |
| The same in `bin\win64` | `"active"`, settings `migrated` | `ReShade64.dll` in the process; ReShade 6.8.0.2158's log: a Vulkan 1.4 instance, every `vkCreateSwapchainKHR` of the runtime redirected, "Recreated runtime environment" with `native-loader\reshade\ReShade.ini` (`KeyOverlay=36`, Home), no error |

So ReShade itself works on the runtime merged on 2026-12-17; only the place it is looked for was wrong.

## The fix

- **The engine guard** (`engine_guard/reshade_settings.h`, the gmsv_ copy, the menu realm of a Remix start, once a
  process): when the game runs from `<root>\gmod_win64.exe`, `remix.reshade` is `"auto"`, RTX sessions have no settings,
  `bin\win64\ReShade.ini` does not exist and the `ReShade.ini` beside the executable does not set `[INSTALL] BasePath`,
  it makes RTX sessions' settings from that `ReShade.ini` with the loader's own `nl::reshade::prepare`, given that folder.
  From the next start every released loader finds them (`own_ini`), keeps them and turns ReShade on.
  `nlengineguard.reshade_settings` says what happened; the menu's console says it once when it made them.
- **The loader's core** gains `game_ini(folder)` and `prepare(root, settings, game_folder)`; the loader's own calls
  still read `bin\win64` (its behaviour unchanged, no loader release).
- Only `gmsv_nlengineguard_win64.dll` changed image; the client copy, the RTX client module and the VR module, which
  link the same core, were rebuilt byte for byte the same (`repo_builds.py refresh`).

## Checks

- C++: the core's new case (a root's `ReShade.ini`, paths absolute against it, the preset copied, the game's files
  unchanged, the probe then finding RTX sessions' settings) and the guard's three (made once; every condition that leaves
  them alone, including `"on"`, `"off"`, `bin\win64`, `BasePath`, a broken `config.json` and no root; an extended path
  prefix and another spelling). The whole CTest suite, 64 tests.
- The package built from the branch, `0.0.0-dev.20261218202858+82a4b1be`, in the PoC with the reporter's layout, two
  starts in a row: the first start's console "[nativeloader] ReShade: prepared: ... with 1 preset(s); ReShade is on in
  RTX sessions from the next start" (the loader's ReShade still off in that start); the second `"active"`, settings
  `kept`, `ReShade64.dll` loaded, the effect search path the root's `reshade-shaders`, ReShade's runtime recreated on
  every swap chain (5) without an error. The paths are written in the lower case GMod loads binary modules with, which
  Windows does not mind.

## Results of the other copies

- **The x86-64 copy** (`bin\win64\gmod.exe`, the `exe_entry_point` route) with the same files in `bin\win64`: the
  loader's own path, `activation.reshade` `"active"`, settings migrated from `bin/win64/ReShade.ini` as before; the
  guard left it alone (no console line).
- **The dev copy** (27327625) without ReShade: RTX active, `activation.reshade` `"off"` as before, no settings made,
  a normal quit. Its console has one Lua error, GMod's `lua/derma/derma_gwen.lua:14` ("attempt to index local 'tex'
  (a nil value)") from a notification panel's paint: the intermittent `GetTexture` nil race ADRs 0331 and 0332
  narrowed, not this change (the dev copy's start earlier the same day had none).

## Left

- **The loader's own fix** goes into the next loader release (ROADMAP): look beside the executable that started the
  game, so the first RTX start has ReShade too. `game_ini` and the `prepare` overload are already in the core.
- A player must start twice; nothing on the main menu says so (no notice was built). The change notes say it.
- The reply on issue 42 is the user's to post.
