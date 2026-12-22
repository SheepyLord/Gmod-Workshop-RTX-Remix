# test_leftovers_popup.py

[ADR 0235](../../docs/decisions/0235-a-window-when-rtx-is-left-without-its-loader.md) and
[ADR 0459](../../docs/decisions/0459-the-leftovers-window-names-the-missing-loader-file.md): the window that
tells a player RTX Remix is left in the game without its loader, or without one of the loader's two files
([`nativeloader_leftovers_popup.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_leftovers_popup.lua.md),
[`leftovers_window.lua`](../../companion/nativeloader/lua/nativeloader/leftovers_window.lua.md)).

```powershell
cd tools; python -m unittest tests.test_leftovers_popup
```

| Test | Checks |
|---|---|
| it returns in an RTX start and with the loader before anything else | the realm, once and `NativeLoaderRTXStart()` checks, then the `BASE_PATH` checks for `bin/win64/winmm.dll`, `bin/win64/wsock32.dll` and `garrysmod/bin/win64/lua_shared.dll` before any hook or include |
| the window needs nothing else of the add-on | the window module has no `include`, `require`, `AddCSLuaFile`, translation call or RTX-start check, and returns `{ Show = Show }` (the server sends its source to a client whose copy is gone) |
| the guard knows both files as the package's own | `_nativeloader_guard.lua` lists them |
| no text names only one of the loader's files; the chat lines fit `ChatPrint` | the English texts of both Lua files and their translations in the six catalogs: each text that names `winmm.dll` or `wsock32.dll` names the other too, in every language; the server's two chat lines have at most 255 bytes |
| the scenarios | [`leftovers_popup_harness.lua`](leftovers_popup_harness.lua.md): no hook in an RTX start, while the loader can start on this branch, or when the game folder cannot be read. With one of the two files missing the window names it. No window, and no file included, on another machine's server (also for a player without the loader who joins a listen server hosted with the package: that server sends the translations without their content, and a failed include made Garry's Mod say "nativeloader" is creating errors), after the server's removal or after Don't show this again. Checks the window with the reason and the journal's lists, the translations read once for it, for a host, in French, without a fresh state, its buttons, without the journal, and the window's limits on files and pages (skipped without LuaJIT) |

The server's side (the state it writes, the short window it sends) is in
[`test_leftovers_lua.py`](test_leftovers_lua.py.md). Exit 0 when every test passes.
