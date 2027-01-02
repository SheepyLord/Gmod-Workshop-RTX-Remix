# bridge_cl.lua

The GMod MCP server's bridge in the client realm of a game a test copy hosts. The server writes it to the copy's
`garrysmod/data/gmod_mcp/bridge_cl.txt`; the server bridge's `SendLua` loader or [`mcp_lua.py`](mcp_lua.py.md)'s
request wrapper loads it with `RunString`. It registers no console command and no network string.

| Function | Does |
|---|---|
| `Hello()` | map, screen size, the local player's index, whether a camera is held or the HUD hidden, the frame rate |
| `Bubble(index, text, seconds)` | a speech bubble over an entity on this screen (`HUDPaint`), as `bridge_sv.lua`'s NPC `say` sends it |
| `HideHUD(on)` | the HUD (`HUDShouldDraw`) and the view model (`PreDrawViewModel`) hidden for a clean picture, or shown again |
| `View{pos, ang or at, fov, hide_hud}`, `ViewOff()` | a held camera (`CalcView`, the player drawn), the HUD hidden unless `hide_hud` is false; released with the HUD back |
| `ConVars(names)` | value, default, help, cheat, replicated, archive, userinfo, minimum and maximum of client convars |
| `Unload()` | releases held camera and HUD overrides (`ViewOff`), clears speech bubbles, removes `gmod_mcp_bubbles`, and clears `GMODMCP` (called on `gmod_detach`) |

`gmod_screenshot` hides the HUD (or holds its camera) before the game's `jpeg` and shows it again after.

Tests: [`tests/test_mcp_tools.py`](tests/test_mcp_tools.py.md) compiles it (lupa); [`session_check.py`](session_check.py.md)
exercises it in a game.
