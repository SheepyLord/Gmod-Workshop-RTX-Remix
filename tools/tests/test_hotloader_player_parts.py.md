# test_hotloader_player_parts.py

Unit tests of a Model Hotloader player model's body-group preset (GitHub issue 47,
[ADR 0438](../../docs/decisions/0438-a-player-model-keeps-its-body-group-preset.md)): each test runs one scenario of
[hotloader_player_parts_harness.lua](hotloader_player_parts_harness.lua.md) under LuaJIT, without starting Garry's
Mod. The harness loads the shipped `packages/model-hotloader/mmd_hotloader/lua/mmdhl/materials.lua`, `actors.lua`
and `bodygroups.lua` whole, and the library panel's `PANEL:Place` as a slice of `ui.lua` (which uses Garry's Mod's
`continue`), written to a scratch file under `out\tmp`.

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_player_parts.py    # from the repository root
```

| Test | Checks |
|---|---|
| `test_the_preset_comes_back_after_the_gamemode_or_a_selector_sets_the_parts` | `sweep`: a character attached as a player model asks the player's client for its parts; the answer is applied and kept; a pass over every bodygroup from `cl_playerbodygroups` (Sandbox's player class, Enhanced PlayerModel Selector) is followed the next tick by the preset; a tool's single part and a pass with other parts stay; a respawn shows the preset; without a preset the gamemode's parts stay |
| `test_the_clients_answer_is_paced_bounded_and_for_its_own_model` | `pace`: an answer within a tenth of a second of the last is dropped, at most 512 parts are read, and one for a model the player no longer has changes nothing |
| `test_the_client_answers_with_the_chosen_preset_else_the_default` | `client`: the panel's choice for the player model, `''` (the authored look), `false` (the default), a deleted choice (the default), a numeric name; the client's answer carries the chosen preset's parts; an edit reaches the server only while the character is this player's player model and only a server that pools the message |
| `test_use_as_player_model_keeps_the_panels_preset` | `panel`: Use as player model keeps the panel's preset (`false` when it is the default, `''` for the authored look while a default exists) and still sends it with the request; an NPC spawn keeps no player choice |

- **Inputs:** the Lua files named above; LuaJIT from `PATH` or `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`.
- **Writes:** its scratch file under `out\tmp`, removed after each test.
- **Skips** every test when LuaJIT is not installed (CI).
- **Exit codes:** unittest's (0 when every test passes).

Each scenario fails on the Lua before ADR 0438.
