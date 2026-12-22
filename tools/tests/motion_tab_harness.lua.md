# motion_tab_harness.lua

LuaJIT harness for [test_motion_tab.py](test_motion_tab.py.md): the companion's Motion importer
creation tab and the Character Motion Importer's builders (`MMDVMDNPC.BuildMotionImporter`,
`MMDVMDNPC.BuildMotionManager`) and windows, under mocked Garry's Mod and Derma.

```powershell
luajit tools\tests\motion_tab_harness.lua <scenario> <tab .lua> <add-on lua\mmd_vmd_npc folder>
```

Scenarios: `late`, `unavailable`, `windows`, `shared`, `fallback`, `remote`, `broken`, `scale`, `guiscaler`, `translations`,
`quiet`, `tool_list`, `timeline`, `debug_windows`, `debug_tags`, `dance_music`, `music_resync`, `own_music`, `debug_replay`,
`actor_tags`, `music_folder`, `music_window`, `music_copies`, `music_over`, `music_left`, `music_names` (what each checks: the
test's table). The add-on's catalogs and lookups are loaded
from `sh_core.lua` (the text between `MMDVMDNPC.I18N =` and its `if CLIENT then` block), then its client files run
whole (`cl_music.lua` before `cl_menu.lua`, as the add-on's autorun includes them); `tool_list` also runs the tool file (`../weapons/gmod_tool/stools/mmd_vmd_npc.lua`) and builds its panel.
The in-game importer's files are left out where the folder has none, so the scenarios that do not need it also run on the
standalone add-on's folder (Workshop item 3718373357: `dance_music`, the `music_` ones, `debug_replay`, `quiet` and others).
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
in-memory `data/` (`file.Write`, `Append`, `Exists`, `Size`, `Delete`) and a `sound.PlayFile` for the test play of each copy,
builds the Motion Manager and selects a motion:
the copy, the index, the offset, the list's Music column, Save Offset and Use the Dance's Music; then Choose Your
Music… opening the music folder's window (ADR 0449), whose Choose a File… opens the dialog with file access and is off,
saying why, without it; without Model Hotloader; and the new phrases in all nine catalogs, each in the language's own
words.

Scenario `music_folder` (ADR 0449, 2026-12-21) gives `data/` as a table of paths with `file.Find`, `file.Open` handles
that read and write it (a read can be cut short after its first chunk), `Rename`, `Time` and a JSON that keeps its
table; `timer.Simple`'s functions run when the scenario flushes them, one chunk of a copy each. It lists the music
folder, copies a file in 16-byte chunks as a dance's own music, refuses a second copy for the same dance, a file that
is no audio, a missing one, a path out of the folder, one over the limit and a read cut short (the earlier choice
whole, no piece of a copy or open file left), takes a choice of another type in place of the earlier one; a name outside
ASCII, which the mocked `file.Open` and `file.Exists` cannot reach (as in the game), played where it is after a test
play through a mocked `sound.PlayFile` (refused when the test play fails, kept by Use the Dance's Music, ended when
the file leaves the folder); a dance playing while the choice changes (mock channels with a position) taking the new
music where it is, its own again after Use the Dance's Music, a paused one staying paused, a dance without music
getting the chosen music; the next start (the add-on's music file run again) taking a copy cut short and leaving a file the
add-on did not write; opens the window
(its title, the folder it names, the list, Use for This Dance, Choose a File… only with an importer), keeps a refusal
in it, shows a line in place of an empty list and the files added while it is open, and opens it from the Motion
Manager's Choose Your Music…; and the twenty new phrases in all nine catalogs.

Scenarios `music_window`, `music_copies`, `music_over`, `music_left` and `music_names` (the review of ADR 0449, 2026-12-21)
share one mock of the game, `music_world`, closer to it than the ones above:

- `data/` takes only the names the game's file functions take (`client.dll`'s path check: plain characters, no two dots in a
  row, under 260 characters), while `file.Find` lists every name;
- a channel holds the `data/` file it plays until `Stop`, and `file.Delete` and `file.Rename` refuse a held file (measured in
  the PoC); a scenario can hold a file itself, as another program would;
- `sound.PlayFile` answers 2 (`BASS_ERROR_FILEOPEN`) for a file it cannot open, a name with two dots included, and 41
  (`BASS_ERROR_FILEFORM`) for one whose content holds the word "noise"; songs end at a length the scenario sets;
- JSON is real text (an empty, cut or zero-filled list does not parse), turns keys that look like numbers into numbers unless
  told not to, and fails on a text that is not UTF-8; `utf8.force` is written out;
- `W.frame` and `W.run` move the clocks and the playing songs and run the follow hook, `W.restart` stops every channel and
  runs `cl_music.lua` again, `W.take` makes a choice to its end and checks that it answered once and closed its files,
  `notification.AddLegacy` records its texts.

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
