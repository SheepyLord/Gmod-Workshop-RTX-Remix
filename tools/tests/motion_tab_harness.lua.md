# motion_tab_harness.lua

LuaJIT harness for [test_motion_tab.py](test_motion_tab.py.md): the companion's Motion importer
creation tab and the Character Motion Importer's builders (`MMDVMDNPC.BuildMotionImporter`,
`MMDVMDNPC.BuildMotionManager`) and windows, under mocked Garry's Mod and Derma.

```powershell
luajit tools\tests\motion_tab_harness.lua <scenario> <tab .lua> <add-on lua\mmd_vmd_npc folder>
```

Scenarios: `late`, `unavailable`, `windows`, `shared`, `fallback`, `remote`, `broken`, `scale`, `guiscaler`, `translations`,
`quiet`, `tool_list`, `timeline`, `debug_windows`, `debug_tags`, `dance_music`, `music_resync`, `own_music`, `debug_replay`,
`actor_tags` (what each checks: the test's table). The add-on's catalogs and lookups are loaded
from `sh_core.lua` (the text between `MMDVMDNPC.I18N =` and its `if CLIENT then` block), then its client files run
whole (`cl_music.lua` before `cl_menu.lua`, as the add-on's autorun includes them); `tool_list` also runs the tool file (`../weapons/gmod_tool/stools/mmd_vmd_npc.lua`) and builds its panel.
Net messages the add-on receives are delivered to its own handlers with the values they carry, read in order
(`receive`); what it sends is counted by name. `tool_list` and `timeline` run one-shot named timers (the coalesced
list refresh, the timeline's request) when the scenario flushes them. Panels record
what is set on them; layout is checked from their docking, order (ZPos, then creation), visibility,
enabled state and texts, not from pixels. GMod's hook rule is mocked: a panel identifier is passed
first and dropped once the panel is removed. Model Hotloader's file access is a mock that records
picks. Unmocked globals are inert stubs (numeric enums are 0); `MMDVMDNPC`, `mmdhl` and `g_SpawnMenu`
stay absent until a scenario sets them.

Scenario `dance_music` (2026-11-16) loads the add-on's music (in `cl_music.lua` since ADR 0433): `sound.PlayFile` gives
a mock channel, `Entity` and `LocalPlayer` mock positions, and the follow hook runs by hand.

Scenario `music_resync` (ADR 0433, 2026-12-20) drives `CurTime` and `RealTime` by hand and gives `sound.PlayFile` channels
whose position moves only while they play (`GetTime`, `SetTime`, `Pause`, `GetState` with GMod's channel states 0-2):
a hitch (1.5 s of real time, 0.1 s of game time), a middling and a small drift, a pause and a resume with the moved
epoch, a game clock that stands still with only `PostRender` called (single player's pause menu), a negative and a
positive offset, `host_timescale`, seeks that land 0.1 s short (learnt, one seek more at most) and seeks that land
0.12 s short of any aim (kept after two tries, a hitch still corrected), and a start without music.

Scenario `own_music` (ADR 0434) gives the file access mock's picks an item whose `Read` answers in two parts, an
in-memory `data/` (`file.Write`, `Append`, `Exists`, `Size`, `Delete`), builds the Motion Manager and selects a motion:
the copy, the index, the offset, the list's Music column, Save Offset and Use the Dance's Music; then without file
access (the Resolve window counted) and without Model Hotloader; and the new phrases in all nine catalogs, each in the
language's own words.

Scenario `debug_replay` (ADR 0435) records the values the debug window's play request writes, feeds it play statuses
(countdown, playing with an epoch, paused, resumed, stopped, missing build) and runs its `Think`.

Scenario `actor_tags` gives vectors `Distance` and `ToScreen` (a screen point the scenario moves), `EyePos`,
`GetViewEntity` and a counting `util.TraceLine`, and records the colour of each tag's title from `draw.SimpleText`.
`debug_tags` counts the tags the same way, from the `HUDPaint` hook.

Scenario `debug_windows` (2026-11-24, ADR 0264) opens the debug window and its camera debug panel, then hides and
shows them through the window's button, `OnContextMenuOpen`, the `mmdvmd_debug_panels` command, the player's own key
(`input.IsKeyDown` mocked, the Think hook run by hand; `MOUSE_FIRST` set to GMod's 107) and `mmdvmd_debug`;
`MakePopup` counts its calls and `notification.AddLegacy` records its texts; it also checks the new texts in all nine
catalogs.

Writes nothing, sends nothing, renders nothing. Prints `PASS <scenario>` and exits 0, or fails an
assertion with a message (non-zero exit).

ADR 0418: the catalog part of `sh_core.lua` includes its phrases, one file a language (`mmd_vmd_npc/i18n/`); the harness serves those includes from the add-on's folder.
