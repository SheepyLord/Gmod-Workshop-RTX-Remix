# motion_tab_harness.lua

LuaJIT harness for [test_motion_tab.py](test_motion_tab.py.md): the companion's Motion importer
creation tab and the Character Motion Importer's builders (`MMDVMDNPC.BuildMotionImporter`,
`MMDVMDNPC.BuildMotionManager`) and windows, under mocked Garry's Mod and Derma.

```powershell
luajit tools\tests\motion_tab_harness.lua <scenario> <tab .lua> <add-on lua\mmd_vmd_npc folder>
```

Scenarios: `late`, `unavailable`, `windows`, `shared`, `fallback`, `remote`, `broken`, `scale`, `guiscaler`, `translations`,
`quiet`, `tool_list`, `timeline`, `debug_windows`, `dance_music` (what each checks: the test's table). The add-on's catalogs and lookups are loaded
from `sh_core.lua` (the text between `MMDVMDNPC.I18N =` and its `if CLIENT then` block), then its client files run
whole; `tool_list` also runs the tool file (`../weapons/gmod_tool/stools/mmd_vmd_npc.lua`) and builds its panel.
Net messages the add-on receives are delivered to its own handlers with the values they carry, read in order
(`receive`); what it sends is counted by name. `tool_list` and `timeline` run one-shot named timers (the coalesced
list refresh, the timeline's request) when the scenario flushes them. Panels record
what is set on them; layout is checked from their docking, order (ZPos, then creation), visibility,
enabled state and texts, not from pixels. GMod's hook rule is mocked: a panel identifier is passed
first and dropped once the panel is removed. Model Hotloader's file access is a mock that records
picks. Unmocked globals are inert stubs (numeric enums are 0); `MMDVMDNPC`, `mmdhl` and `g_SpawnMenu`
stay absent until a scenario sets them.

Scenario `dance_music` (2026-11-16) loads `cl_menu.lua`'s music: `sound.PlayFile` gives a mock channel, `Entity` and
`LocalPlayer` mock positions, and the follow hook runs by hand.

Scenario `debug_windows` (2026-11-24, ADR 0264) opens the debug window and its camera debug panel, then hides and
shows them through the window's button, `OnContextMenuOpen`, the `mmdvmd_debug_panels` command, the player's own key
(`input.IsKeyDown` mocked, the Think hook run by hand; `MOUSE_FIRST` set to GMod's 107) and `mmdvmd_debug`;
`MakePopup` counts its calls and `notification.AddLegacy` records its texts; it also checks the new texts in all nine
catalogs.

Writes nothing, sends nothing, renders nothing. Prints `PASS <scenario>` and exits 0, or fails an
assertion with a message (non-zero exit).

ADR 0418: the catalog part of `sh_core.lua` includes its phrases, one file a language (`mmd_vmd_npc/i18n/`); the harness serves those includes from the add-on's folder.
