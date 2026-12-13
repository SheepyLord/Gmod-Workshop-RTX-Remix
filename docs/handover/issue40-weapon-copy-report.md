# A second weapon floating in first person (GitHub issues 39 and 40; report)

Claude, 2026-12-12, on the branch `issue40` (worktree `out\worktrees\i40`, from `origin/main` `85fa16f1`). The user's
"Address https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/40 and #39 first", with their "Will fix today" on
both issues; after the reports could not be reproduced, their "No, ship the guard". Package only: the runtime part's
Remix layer; no loader, runtime binary, native module or package Lua change. Decision:
[ADR 0393](../decisions/0393-the-players-copies-are-the-players-at-any-distance.md).

## The reports

- **Issue 40** (open): "Selecting any weapons causes a second viewmodel to be created and displayed", with only the RTX
  Remix item. Three 4K screenshots: a Model Hotloader character as the player model, the .357 and the gravity gun; the
  .357's world model small in front of the camera, at the hand and aimed where the player looks, beside the view model;
  the character's chest at the bottom. The reporter's `loader.log`: loader 1.0.5 started from `wsock32.dll` in
  `<root>\gmod_win64.exe` (the public branch, the diagnostics' "unknown" branch), package
  `0.0.0-dev.20261212015059+4ae98331`, medium tier, the x86-64 render recipes not applicable.
- **Issue 39** (closed by the user as a duplicate): "how to remove this orange physic gun" on gm_poolrooms, an RTX 4050
  Laptop; the physics gun's world model over the floor, a dark blob below it. The same reporter's issue 38 (2026-12-11,
  13:54 UTC) showed the tool gun's world model floating on gm_bigcity: before the NikNaks rounds of 2026-12-11, with the
  package of 2026-12-08.

## What the floating model is

Details and references: [RESEARCH](../RESEARCH.md), "The weapon copy floating in first person (GitHub issues 39 and 40)".

- The RTX fixes' weapon copy (`rtx_pseudoweapon`) is drawn exactly there: a client-side copy of the held weapon on the
  player's hand, with private textures that carry Remix's player-model category, so the weapon casts its shadow and
  shows in reflections but stays out of the camera's view ([ADR 0252](../decisions/0252-the-weapon-copy-draws-only-with-its-private-textures.md)).
  In first person the hand is in view only looking down, as in every screenshot.
- The runtime keeps a player-model piece out of the view only within 34 units across and 64 up or down of the body
  piece it finds, measured between the pieces' transforms: the first bone for a model skinned on the GPU, the map's
  origin for one skinned on the CPU. Past that the piece is drawn as an ordinary object.

## What was tried

A copy of the public build (`GarrysMod_Pub27128702`, version 2026.12.03) with the published package
`0.0.0-dev.20261212015059+4ae98331`, this worktree's loader, 1280x720, both copies on (players' default; the copy's
saved settings had them off), each weapon held for ten seconds and the view pitched 50 degrees down. Scratch driver and
probe: `out\worktrees\lu\out\issue40` (`run_repro.py`, `probe.lua`, `server.lua`), not tracked.

| Run | Map | Player model | Cheats | Else | What showed |
|---|---|---|---|---|---|
| 1 | gm_construct | Kleiner | on (console start) | the .357, physics gun, tool gun | nothing; the weapon copy's materials `0x80000`, the body copy's `0x180000` |
| 2 | gm_construct | a Model Hotloader character | on | | the character's body looking down (the Hotloader's own draw for the body copy), no weapon; Remix's welcome window covered the middle |
| 3 | gm_construct | Kleiner | off after the map loaded | `mat_softwareskin` 0 | nothing |
| 4 | gm_construct | Kleiner | off before the map loaded | as a menu start | nothing |
| 5 | gm_construct | Kleiner | on | six shots in the first five seconds after each switch | nothing |
| 6 | gm_poolrooms (Workshop 2849511871) | Kleiner | on | | nothing; the body copy's shadow as a dark blob below, as in issue 39's screenshot |
| 7 | gm_construct | Kleiner | on | Hardware Skinning (`r_forcehwskin 1`) | nothing |
| 8 | gm_construct | Kleiner | off before the map loaded | Hardware Skinning | nothing (night by then; brightened to check) |
| 9 | gm_construct | Kleiner | off before the map loaded | a four-slot listen server | nothing |
| 10 | gm_construct | Kleiner | off before the map loaded | the package with the guard | nothing; the runtime reads both distances as `1e+06` |

In every run both copies carried their categories. Learned on the way, for the next attempt:

- **A menu start, emulated.** GMod's New Game screen runs `sv_cheats 0` before the map (`control.NewGame.js`), and
  the engine puts every cheat variable back to its default. Lua cannot set `sv_cheats` (client `RunConsoleCommand` is
  ignored, the server's `game.ConsoleCommand` prints `blocked! (sv_cheats)`); the console can. A map started with
  cheats off needs the console's `sv_cheats 0` and `map` again, and a probe that starts with that map: an autorun file,
  since the map change ends the client's Lua, and with cheats off `lua_run_cl` does nothing unless `sv_allowcslua` is 1.
- **Remix's welcome window** stays open while the cursor rests on it; on the hidden desktop the cursor sits in the
  window's middle. Moving it from Lua (`input.SetCursorPos`) stopped the probe's `Think`.
- **The Hardware Skinning cookie.** The RTX fixes keep `r_forcehwskin` in `cl.db`'s cookie table; runs 7 and 8 set it
  and removed the row again (the copy had none).

## What changed

- `tools/remix_defaults.py` pins `rtx.playerModel.horizontalDetectionDistance` and `verticalDetectionDistance` at
  1,000,000 (`PLAYER_DETECTION`); `packages/runtime/layers/classic_remix_defaults.conf` regenerated and imported
  (`inputs.py import runtime --file`), two lines at its end; `test_runtime_tiers.py`'s baseline hash and a test in
  `test_remix_defaults.py`. The runtime part's index also lost an absolute local path left by the import of 2026-12-05.
- [`shadow_copies_session.py`](../../tools/qa/shadow_copies_session.py.md)'s `verify` looks down at the weapon copy with
  the tool gun and the .357, and every state records `sv_cheats` and `mat_softwareskin`; its doc says what a menu start
  takes.
- ADR 0393; CHANGELOG (with the request to reporters), ROADMAP, RESEARCH; the decisions index also gets ADR 0390's row,
  missing since 2026-12-11.

## Tests

- The Release gate (`tools\test.ps1 -Config Release`) on the branch: conventions OK, CTest 64 of 64, Python 2,850
  tests OK (15 skipped).
- `test_remix_defaults.py` checks that the two distances are pinned whatever the inputs say and that the shipped layer
  is what the generator makes of itself; `test_runtime_tiers.py` holds the layer's new hash.
- The package built from the branch (`build_package.py --require-nlctl`), `0.0.0-dev.20261212223752+ec554707`:
  3,508,350,131 bytes, 106 more than the published one (the two lines), content digest `45104cb7`. Run 10 above played
  it: the runtime's log reads both distances as `1e+06`, and the copies stayed out of view.
- Pushed to `main` as `5f01a0b0`; its publish uploaded `0.0.0-dev.20261212235649+055c3e7f` to item 3829070317, content
  digest `45104cb7`, the package run 10 played. Steam's record of the item: 3,508,350,131 bytes, updated 2026-12-12
  23:58 UTC.

## Not done, and what would settle it

- The reporters' trigger. What a reporter could tell: whether unticking Pseudoweapon Enabled (the spawn menu's RTX
  Remix tab > Rendering > Base Options) removes the second weapon (the copy, or something else); whether it shows
  looking straight ahead or only down; Hardware Skinning (the same panel) and Body height offset (Rendering > Player
  models); the map; the console's lines from `[gmRTX]` and `[RemixCategoryManager]` after a weapon switch. Replies are
  drafted for the user; nothing is posted.
- A Model Hotloader character as the player model is drawn by the Model Hotloader for the body copy with its own
  materials (`player_copies.lua`): looking down shows the character's body without the head, hair and arms. Issue 40's
  third screenshot shows it; it is unchanged.
