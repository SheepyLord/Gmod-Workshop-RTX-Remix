# mcp_tools.py

The GMod MCP server's 25 tools: input schemas, descriptions and handlers. `tools()` lists them; `run(tool, context,
arguments)` validates the arguments, calls the handler and turns its answer (a value, as JSON text) or its
`ToolError` (`isError` with the reason and the data, such as the gate) into a tool result. Text answers are cut at
60,000 characters. What each tool does: [README.md](README.md#tools).

## How the handlers decide

- **A session**: `session` names it; while one game runs it may be left out. A game that ended answers with its
  record (normal quit, exit, crash reports).
- **Field game & attach** ([ADR 0795](../../docs/decisions/0795-gmod-mcp-field-game-and-attach.md)): `gmod_copies`
  lists `field` alongside test copies; `gmod_start` and `gmod_attach` both refuse the field install unless
  `allow_field: true` is passed on explicit user request. `gmod_start` on `field` defaults to `visible: true`,
  `workshop: true`, `map: null` (menu), `idle_minutes: 0`, `insecure: false`, user display settings preserved and no
  `settings_back`. `gmod_attach` attaches to an already-running `Valve001` window (with or without `-condebug`) and
  `gmod_detach` (as well as `gmod_quit` on an attached session) unloads Lua bridges, restores convars, cleans temporary
  files and leaves the game running.
- **Mode** (`mcp_session.Session.mode`): `singleplayer` and `listen_host` are games this copy hosts; `client` is a
  game on another server; `menu`; `loading` while a map loads. `gmod_start`, `gmod_attach`, `gmod_map` and
  `gmod_console` (for `map`, `connect`, `disconnect`) set it; `gmod_status` also re-probes attached/field sessions if a
  map was loaded manually in the UI.
- **Host-only tools** (`gmod_world`, `gmod_events`, `gmod_npc`, `gmod_spawn`, `gmod_entity`, `gmod_camera`, most of
  `gmod_player`) refuse other modes and say why. On another server `gmod_player` presses the player's own keys
  (`+forward`...`-forward`, `+jump`...) and chats (`say "<text>"`), and `gmod_module` builds a client module
  (`realm` client by default there).
- **Refusals in console output** (unknown command, a cheat command without `sv_cheats 1`, a replicated variable,
  a blocked command) come back in `refusals`, each with the gate and `you_can_change_it` (true when this copy hosts
  the game) and how.
- **Chat** goes out in every mode as the player's own words: `gmod_console` sends `say ...` as typed, and
  `gmod_player say` goes through the server bridge in a game this copy hosts or as a console `say "<text>"` on another
  server (`chat_text`: one line, at most 200 characters, `"` and `;` replaced). `pace_chat` spaces a session's
  `say` lines 0.7 s apart: Source's `say` drops a player's line that comes within its talk interval (0.66 s in the
  Source SDK) of the last, as a second line 0.1 s after the first was in check10. The first version refused chat in
  multiplayer; the user removed that on 2026-12-17.
- **Convars** changed with `gmod_convar set` are recorded with their earlier value and put back by `gmod_quit`.
- **Screenshots**: the game's own `jpeg <name> <quality>` (it captures the presented frame, path traced under RTX)
  with the HUD and view model hidden by the client bridge in a hosted game; `method: window` uses PrintWindow
  (RTX games only: without RTX the hidden desktop's window is black, and the tool never falls back to a screen grab,
  which would show the person's screen). Pictures wider than `max_width` (1280) are scaled down as JPEG.
- **Live add-on paths**: relative to `garrysmod/addons/gmod_mcp_live/lua`, `.lua` files only, no `..`. Refused on
  attached games unless `addons/gmod_mcp_live/lua` was already mounted before launch.

Tests: [`tests/test_mcp_tools.py`](tests/test_mcp_tools.py.md).
