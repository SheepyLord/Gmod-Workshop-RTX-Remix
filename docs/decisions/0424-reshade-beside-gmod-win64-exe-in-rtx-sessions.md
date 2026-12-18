# 0424. ReShade beside gmod_win64.exe in RTX sessions

- Status: Accepted (2026-12-18)
- Decided by: the user ("Package now, loader later"), for GitHub issue 42
- Builds on: [0028](0028-reshade-in-rtx-sessions.md) (ReShade in RTX sessions), [0308](0308-the-loader-on-the-main-branches.md)
  (the loader on the main branches), [0309](0309-the-packages-native-modules-on-both-engine-lines.md) (the engine
  guard's game folder), [0311](0311-render-recipes-from-a-signed-file.md) (the engine guard links the loader's core)

## Context

GitHub issue 42: "ReShade stops working after installing RTX Remix", on Garry's Mod's main branch with loader 1.1.0.
ADR 0028 turns the package's ReShade on in RTX sessions (`remix.reshade` `"auto"`, the default) when the game has a
ReShade, which it recognises by `bin\win64\ReShade.ini`: the folder of the x86-64 branch's `bin\win64\gmod.exe`, the
only game the loader ran then. On the default, prerelease and dev branches the game is `<root>\gmod_win64.exe`, and
ReShade's setup puts its `ReShade.ini`, `d3d9.dll`, presets and `reshade-shaders` beside it. Every released loader
looks only in `bin\win64`, so RTX sessions started without ReShade. Reproduced in a copy of the public build with the
live package: `status.json` `activation.reshade` said `"off"`, "neither the game has a ReShade (bin/win64/ReShade.ini)
nor RTX sessions have ReShade settings". With the same files in `bin\win64` the package's ReShade 6.8.0 started on
today's runtime, created its Vulkan 1.4 instance and drew on every swap chain the runtime made.

Every released loader also turns ReShade on when RTX sessions already have their own settings
(`native-loader\reshade\ReShade.ini`), and the engine guard, which ships in the package, links the loader's core
library with its ReShade code.

## Decision

1. **The engine guard makes RTX sessions' ReShade settings from the ReShade beside `gmod_win64.exe`**
   (`engine_guard/reshade_settings.h`): in the menu realm of a Remix start, once a process, with the loader's own
   `nl::reshade::prepare` given that folder (effect, texture and other paths made absolute against it, presets copied,
   the game's files never written). Only when the game runs from `<root>\gmod_win64.exe`, `remix.reshade` is `"auto"`,
   RTX sessions have no settings yet, `bin\win64\ReShade.ini` does not exist (the loader takes that one) and the
   `ReShade.ini` beside the executable does not set `[INSTALL] BasePath` (as ADR 0028 refuses for `bin\win64`). From the
   next start every released loader finds the settings and turns the package's ReShade on with the player's effects
   and presets. `nlengineguard.reshade_settings` says what happened; the menu's console says it once when it made them.
2. **The loader's core gains `game_ini(folder)` and `prepare(root, settings, game_folder)`**; the loader's own calls
   are unchanged (`bin\win64`), so no loader release is needed now.
3. **The loader itself looks beside the running game's executable in the next loader release** (the user's "loader
   later"): then the first RTX start has ReShade too.

## Consequences

- A player on the default branch with ReShade gets it in RTX sessions from the second start after this package; the
  first start prepares the settings while the runtime already runs. The change notes and the issue reply say to start
  twice.
- After that the settings in `native-loader\reshade` are RTX sessions' own (ADR 0028, point 4): later changes to the
  `ReShade.ini` beside the executable reach RTX sessions only after `native-loader\reshade\ReShade.ini` is deleted.
- `"on"` and `"off"` are unchanged; on the x86-64 branch the loader does it as before. The Direct3D 9 ReShade beside the
  executable still never loads in an RTX session (ADR 0028, point 1), and keeps working without RTX.
