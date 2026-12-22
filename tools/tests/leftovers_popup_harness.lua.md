# leftovers_popup_harness.lua

LuaJIT harness for [ADR 0235](../../docs/decisions/0235-a-window-when-rtx-is-left-without-its-loader.md) and
[ADR 0459](../../docs/decisions/0459-the-leftovers-window-names-the-missing-loader-file.md): runs the
companion's real `autorun/client/nativeloader_leftovers_popup.lua` and `nativeloader/leftovers_window.lua` in a mocked
client realm: the data folder, the game folder (`BASE_PATH`, with `bin/win64/winmm.dll`, `bin/win64/wsock32.dll`, the
default branch's `garrysmod/bin/win64/lua_shared.dll` and the loader's journal `native-loader/state.json`), the
translations, timers, `gui.OpenURL`, `SetClipboardText` and a VGUI stand-in from
[`leftovers_test_lib.lua`](leftovers_test_lib.lua.md). The clock is fixed; the journal lists the RTX package's files in
each place and another package's beside them.

```powershell
luajit tools\tests\leftovers_popup_harness.lua <repository root> <scenario>
```

| Scenario | Checks |
|---|---|
| `rtx` | no `InitPostEntity` hook in an RTX start; nothing included |
| `loader`, `loader-x64`, `loader-x64-both` | the same while the loader can start: both files on the default branch, `winmm.dll` alone and both files on the x86-64 branch |
| `unreadable` | the same when the game folder cannot be read |
| `no-wsock32`, `no-winmm`, `no-winmm-x64`, `no-wsock32-french` | one of the loader's files is missing (the default branch without `wsock32.dll` or without `winmm.dll`, the x86-64 branch without `winmm.dll`, and in French): the window names it, lists the other one to delete by hand, tells the player to put both back, and shows no reason although an earlier game's state is there |
| `remote` | on another machine's server: no window, and nothing included (there an include of the translations fails: that server sends them without their content) |
| `joined` | a player without the loader (no state, no journal) who joins another machine's listen server: no window, nothing included |
| `removed`, `partly` | the server removed the package (a fresh state): no window (the server shows its own), nothing included |
| `dismissed` | after Don't show this again: no window, nothing included |
| `refused`, `gone-x64`, `host`, `french` | both files gone: the window (single-player, the x86-64 branch, a listen server's host, French): nothing included before the map, the translations read once for the window; the title, the explanation, the server's reason, the recommendation, the package's add-on folders sorted (`!advanced_material_editor, nativeloader, remixbinary`), modules, Remix mods and data folders from the journal and none of the other package's, the last step, four buttons |
| `stale`, `no-state` | a state from another game (an hour old) or none: the window, without a reason |
| `click` | Open the release page opens the latest release and keeps the window; Copy these steps puts the steps and the page on the clipboard and says Copied; Don't show this again writes `dismissed` and closes |
| `no-journal` | without the journal: the main folders by name and the uninstall steps on GitHub, no lists |
| `window-paths` | the window writes nothing outside `nativeloader_companion/` (`..`, another folder) and opens nothing that is not `https://` |

Prints `PASS <scenario>` and exits 0, or stops with the failed check. Run by
[`test_leftovers_popup.py`](test_leftovers_popup.py.md). No side effects.
