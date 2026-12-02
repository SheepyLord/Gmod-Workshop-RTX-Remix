# active_ui.lua

The Dynamic Active Ragdoll's settings page
([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)), client only, included by
the add-on's autorun after [active.lua](active.lua.md), whose `M.SETTINGS` it shows. The rows are built once
(`rows`) through `physics_settings.lua`'s `mmdhl.SettingsTab` and `mmdhl.SettingsForm`, so both places show the same.

- **`mmdhl.BuildActiveSettings(parent, s, fonts, styleChoices)`** builds the page of the library's third Physics &
  Performance sub-tab ([ui.lua](ui.lua.md)); **`mmdhl.BuildActiveSettingsForm(form)`** puts the same rows into a
  collapsed form on the Utilities Characters page.
- **The rows:** a status line that follows the server's word twice a second (the global string `MMDHLActiveStatus`:
  off, on, waiting for the engine, on but the engine is not installed, on but it did not start and why); the on/off
  switch; which hits hand a living character over (every hit, only the hit that kills, nothing); the smallest hit
  that counts, the knock-down health, the get-up time and the corpse time; a line on the right-click entries and
  the health of a ragdoll brought to life; muscle strength, hit force, head shots and the most bodies at once;
  under More, whether a hard push takes a character down and the console output; Restore Defaults (every setting,
  the switch left as it is); and a line that names the engine and its licence.
- **Whose settings:** the server's console variables. Only the game's host changes them (single player, or the host
  of a listen server): for everyone else each row is greyed and takes no input (`serverRow`), and the status line
  says so.

Every text comes from the add-on's catalogs (`mmdhl.active.*`, `mmdhl.physics.subtab.active`), in the seven
languages.
