# life_ui.lua

Builds [Life and Feelings](life.lua.md) for the Model Hotloader library's Physics & Performance tab
(`mmdhl.BuildLifeSettings`) and Utilities → Characters (`mmdhl.BuildLifeSettingsForm`). Both use the same rows
through [physics_settings.lua](physics_settings.lua.md). The Hotloader's client autorun loads the module.

Choose a character by looking at it. The voice, temper, expression profile and preview share one selection per frame.
The host or an admin can keep voice and temper choices for the model. Guests can only change characters they may touch.
The local profile follows the full asset ID. The [Model expressions editor](life_client.lua.md) maps mouth shapes and lets the player set tears, sweat and blush independently on compatible models. The reset inside that editor applies to mappings and effects for one model.

The main rows include the Life switch, visible breathing, feeling strength and duration, the four stages, the two
body response sliders, drowning and three master volumes. The host can set the chance of a reversible faint
after a nonfatal head hit (`mmdhl_life_head_faint`, 0–100%, initially 15%). Zero turns the roll off.
Additional groups keep related settings together.

- **Expressions and final gaze** controls repeated hits, passive facial reactions, final gaze modes, eyelid opening, eye displacement and jaw
  movement. The Active Ragdoll page sets the shared expression style, strengths and tracking.
- **Movement and reactions** controls wound protection, fingers, resting motion, brief tension, stumbling, quieter
  sequences and the separate passive damage threshold. When EEER is present the host can copy its threshold and
  cap deliberately. A tooltip previews both numbers. Mortality remains independent.
- **Voice and breathing mix** separates resting from post-effort breaths and provides levels for emotional and
  passive sounds. Preview nine nonverbal reactions on the selected character. A missing library, a missing
  match, a muted volume and a failed start each have their own message.
- **Game voices** gives the host independent choices for NPC speech and pain sounds. Stock speech stays on
  by default. Recognized lines or cries can use a nonverbal replacement when available or be explicitly muted.
- **Crowd limits and repeatability** shows the actual nested moving, passive and nerve budgets and the seed used
  for new comparisons. Saved characters retain their own seed.
- **More** includes character categories, weight, buoyancy, resting budget and local visibility options.

Host-only controls are disabled on guests. The reset button changes non-default values the viewer can edit, preserving
the master switch, voices, tempers, expression profiles, mouth assignments and per-model effects.

## Character menu

Hold C and right-click an imported character. The one `mmdhl_life` property contains these groups when applicable.

- **State** shows the accepted condition. Wake can clear deliberate sleep or passive behaviour or help after a
  reversible faint. It never starts a fresh life. A faint during sleep, unconsciousness after fatal injury and
  passive behaviour from damage each have their own label. A threshold can still be superseded with Passive now.
  Wake is unavailable while submerged or while the server reports a depleted airway (mask 32 of `Life.AIR`).
  A change in that flag invalidates an open selection. A server without it keeps the earlier state check.
  An NPC and its stand-in have no Fully kill now or Make lifeless.
- **Physics** offers Bring to life for an independent lifeless, dying or dead ragdoll. Once awake, Stand up asks
  the [Active controller](active.lua.md) to balance it. Put down releases that controller. With Life disabled the
  controller retains its original Bring to life action. A character present before activation cannot start a
  new controller. Stand up and the standing NPC actions that require a body explain when to spawn a new
  character. Independent Life actions and an existing held NPC's Wake remain available.
- **Behaviour** offers voice, temperament, local contact sounds, the model expression editor and test events.
  The client rechecks the selected binding even for local preferences.
- **Diagnostics** appears with developer mode, Active debug or an active Life trace. Show state and control
  displays local details in chat and can request one server strain sample for the host or an admin. Copy local
  summary writes only the displayed character's local state and control information to the clipboard.

Checks reflect server selections. A changed binding closes the submenu. Scrolling limits the height and a
shortened label keeps its full text in the tooltip. The [menu fixture](../../../../../tools/tests/character_menu.lua.md)
exercises the transports, layout and stale selections.

The seven phrase catalogs live in `resource/localization/`. No UI timer or network message is required while the
page is closed. This module runs in-game and has no process exit code. The [settings regressions](../../../../../tools/tests/test_hotloader_settings_recovery.py.md)
exercise both sets of rows, host and guest choices, previews and localization.

Under facial expressions, the host can adjust Enemy composure from the full ordinary response to the previous combat expression.

A client with older native modules sees a localized notice on the Life and Active pages explaining which facial settings require an update.

A dropdown reads back the accepted choice after each selection. A rejected edit cannot leave the menu displaying the uncommitted value.

The mix section has a local selector for quiet player reactions. It does not affect ordinary NPCs
or player voice chat.
