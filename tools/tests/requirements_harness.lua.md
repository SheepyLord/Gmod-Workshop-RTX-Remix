# requirements_harness.lua

The LuaJIT side of [test_requirements_notice.py](test_requirements_notice.py.md): runs the companion's real menu script
[`nativeloader/menu/requirements.lua`](../../companion/nativeloader/lua/nativeloader/menu/requirements.lua.md)
([ADR 0335](../../docs/decisions/0335-the-minimum-specification-and-gmods-warnings-under-rtx.md), and the Texture detail
raise and warning of [ADR 0425](../../docs/decisions/0425-texture-detail-raised-to-high-for-an-rtx-session.md)) in a mocked menu realm,
then checks one scenario.

```powershell
luajit tools\tests\requirements_harness.lua <repo> <scenario>
```

Scenarios: `hidden`, `tab`, `meets`, `below`, `rules`, `old_module`, `preview`, `translations`, `texture_detail`, `outside` (what each
checks: the table in [test_requirements_notice.py.md](test_requirements_notice.py.md)).

The mocks:

- **GMod's problems** as `garrysmod/lua/menu/problems/problems.lua` keeps them: the globals `Problems` (by id or text)
  and `ErrorLog`, `FireProblem`, `ClearProblem` and a Lua error, each recounted as `RecountProblems` does and sent to
  the main menu panel `pnlMainMenu:SetProblemCount(count, severity)` (`mainmenu.lua`), whose last call is the warning
  sign; at each start the four hardware warnings and the four configuration warnings of an RTX start, and
  `screen_res`, which is not RTX's. `gmodProblems()` defines them and the main menu anew, as GMod's `menu_reload` does.
- **GMod's Problems window**: the control table `ProblemsPanel` (`vgui.GetControlTable`), created as
  `scriptedpanels.lua` creates one (its base, its fields merged in, then `Init`), whose `Init` adds GMod's three tabs to
  a property sheet (each tab with an image whose material can change); `OpenProblemsPanel` opens it on the Lua errors
  when there are any, else on the Problems tab.
- **The RTX client module's menu API**: `read` for the companion's translation catalog, `system` answering a
  computer's facts (or nil and why, or absent for an older module); the loader's start-up report (`file.Read` of
  `native-loader/status.json` and `util.JSONToTable` hand over a table).
- **Derma**: panels that record their parent, docking, text, visibility and what their `Paint` draws, buttons with
  their `DoClick`; text measured from the font's size (half its height per character), so the 4K layout is about twice
  the height of the 1080p one; cookies, convars, `GetConVarNumber` for numeric convars (`mat_picmip`; GMod's 0 for one it
  does not know), the menu realm's `RunConsoleCommand` (each call recorded; `mat_picmip` set at once, held until the
  scenario lets the next frame run, or no such function), `SysTime` as a clock the scenario moves, timers (the watchdog
  and the Texture detail's one-second check run by hand), console commands, `language.GetPhrase` with GMod's English
  phrases.

Each run loads the script again with the same cookies, as a new start does. The tab's text is what its view draws once
laid out at a width, wrapped lines joined by a space, a size's no-break space read as a space.

**Output:** `PASS <scenario>`, exit 0; a failed check raises an error naming what was expected (exit 1).
**Writes:** nothing on disk.
