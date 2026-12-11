# test_niknaks_note.py

Tests the companion's main-menu note asking a Steam account that does not subscribe to NikNaks (Workshop item
2861839844) to subscribe
([`nativeloader/menu/niknaks_note.lua`](../../companion/nativeloader/lua/nativeloader/menu/niknaks_note.lua.md)).

- Source checks: the script's first line of code returns outside the menu realm and on a second run; it names NikNaks'
  Workshop item; the companion's guard lists the file as the package's own.
- Each scenario of [`niknaks_note_harness.lua`](niknaks_note_harness.lua.md) under LuaJIT (on `PATH`, or
  `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`; skipped when neither exists): the note for an account whose list
  kept its size without NikNaks; nothing while the list is empty or still growing, or from two looks a second apart,
  and the looks ending after two minutes; nothing for a subscribed account (in the list, or `steamworks.IsSubscribed`); never over a game or a load;
  waiting while the PBR note is shown; ten seconds on screen with the time held under the pointer; Hide; Don't show
  again kept at the next start; the console commands; `gui.OpenURL` for the item (Steam's file view without it); a later
  subscription closing the note, with the menu's hook or after Open; the player's language; a failed build said once;
  a second run; outside the menu realm.

## Usage

```powershell
python -I tools\tests\test_niknaks_note.py
```

Run by `tools\test.ps1` with the other tests. No side effects; exit code 0 when every test passes.
