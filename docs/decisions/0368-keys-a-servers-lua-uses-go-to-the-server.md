# 0368. Keys a server's Lua uses go to the server

- Status: Accepted 2026-12-06, at the user's request after their test on their own server: "the server's key bind
  should be applied to override player's keybind due to some mode need custom keys", and, asked what they meant,
  "server's game mode or UI might register some keys for special functions like "p" for voice chat".
- Builds on the server view ([ADR 0364](0364-the-server-view-is-a-live-window-on-the-game.md)).

## Context

GMod never lets a server set a player's binds, and a mode or interface that wants a key reads it itself: in
`PlayerButtonDown`, with `input.IsKeyDown(KEY_P)`, in `PlayerBindPress`. The player's own bind on that key runs as
well. In the user's log from their server, a key of theirs bound to `faceanim_hotkey_play`, a command of a
single-player add-on, sent that command to the server at each press, and the server answered
`Unknown command: faceanim_hotkey_play` (ten times in a row). A bind of the player's on a key the mode uses does the
same, or runs an add-on's function in the middle of the mode's.

On a server that blocks client Lua the server view compiles every file of the server's client Lua, and the module sees
the packed code a reviewed transport compiles: together they see each key the server's Lua names.

## Decision

On another player's server, where the server view runs:

- The module notes every name of GMod's key and mouse-button enums (`KEY_P`, `MOUSE_4`) that the server's client Lua
  names, as whole tokens, in what the view compiles and in packed code (`server_keys.cpp`); the bounds `KEY_NONE`,
  `KEY_FIRST`, `KEY_LAST`, `KEY_COUNT` and their `MOUSE_` forms are not keys. At most 1,024 names a realm.
- The view adds one `PlayerBindPress` hook of the package's own (hidden from the server's Lua as all of them are). On
  a key the server names, the player's bind runs only if each of its commands is one of GMod's controls (movement,
  attack, use, voice, chat, the scoreboard, weapon slots, the F1 to F4 menus, the spawn and context menus, undo,
  noclip, the Sandbox spawn and tool commands), a setting (a convar), a Lua command that is not the package's (the
  server's own or GMod's), or an alias of those. Any other bind gives way: the hook answers true, GMod does not run
  it, and the key does what the server's mode does with it.
- Binds on every other key run as always. Single-player and a server the player hosts have no view, so nothing
  changes there; the player's binds and `config.cfg` are never changed.

## Consequences

- A mode's own keys work without the player's other binds getting in the way, and the server no longer receives the
  player's single-player add-on commands from those keys.
- The hook answers true, so `PlayerBindPress` hooks after it and the gamemode's own `PlayerBindPress` do not see
  that one press. A mode reads its own keys in other ways or by GMod's controls, which still reach it.
- A bind to a command only the server has (a server-side `concommand.Add` the mode asks players to bind) gives way
  too where the server's client Lua also names that key.
- Servers that allow client Lua have no view, and their keys are not noted.
- A key the server's Lua names only for its menus (a key picker, a text field's Enter) counts as taken; GMod's
  controls on such keys still run.

## Verification

[`test_server_view.py`](../../tools/tests/test_server_view.py.md) (`keys`), `nl_client_catalog_tests` (`server keys:`),
and the live fixture of the [merge report](../handover/server-view-merge-report.md).
