# active_ui.lua

The Character behaviour group exposes attention, head turn and tilt, torso follow, gaze and expression controls. Under Touch and pull, the leg self-collision selector applies the host’s choice to active characters. Delirium internal contacts are the default. Source pairs and Off can also be selected during a hold.

The Dynamic Active Ragdoll's settings page
([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md),
[ADR 0305](../../../../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md),
[ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)), client only, included by
the add-on's autorun after [active.lua](active.lua.md), whose `M.SETTINGS` it shows. The rows are built once
(`rows`) through `physics_settings.lua`'s `mmdhl.SettingsTab` and `mmdhl.SettingsForm`, so both places show the same.

- **`mmdhl.BuildActiveSettings(parent, s, fonts, styleChoices)`** builds the page of the library's third Physics &
  Performance sub-tab ([ui.lua](ui.lua.md)); **`mmdhl.BuildActiveSettingsForm(form)`** puts the same rows into a
  collapsed form on the Utilities Characters page.
- **The rows:** a status line that follows the server's word twice a second (the global string `MMDHLActiveStatus`:
  off, on, waiting for the engine, on but the engine is not installed, on but it did not start and why); the on/off
  switch; under Living characters, which hits hand a living character over (every hit, only the hit that kills,
  nothing), the smallest hit that counts, varied reactions, what a shot that passes close does (a staggering
  character flinches, living characters flinch too, nothing), the knock-down health, the get-up time, the time its
  picture takes back to its animation and the corpse time; under Weapons and hands, what becomes of a held weapon
  (by its size, always kept, always dropped), what a staggering character does about whoever hit it (points its
  gun, points and fires, only looks) and finger motion; under Ragdolls, a line on the right-click entries and the
  health of a
  ragdoll brought to life; under Body, muscle strength, hit force, head shots, the most bodies at once and whether characters are drawn at any distance
  (`mmdhl_keep_drawn`, each player's own, [seen.lua](seen.lua.md)); under
  Touch and pull, how many characters carry body shapes and within what range, how hard a prop's push must be to
  start a reaction, how fast a player must run into a character to shove it, impact damage, whether the physics
  gun pulls a character and how hard, how much a carried character struggles (`_struggle`, 60 %; 0: it hangs and
  looks), whether walls stop a body and how hard a body hits glass; under More, whether
  a hard push takes a character down and the console
  output; Restore Defaults (every setting, the switch left as it is); and a line that names the engine and its
  licence. One setting has no row: the engine's extra reactions (`_reactions`, for trials). A setting with a few
  named values is one combo box (`choice`), shown as the server has it.
- **Whose settings:** the server's console variables. Only the game's host changes them (single player, or the host
  of a listen server): for everyone else each row is greyed and takes no input (`serverRow`), and the status line
  says so.

From the fourth round ([ADR 0310](../../../../../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md)) six more rows: under the living characters the flinch's share, the
seconds a character stays unsteady, the share of health under which it stays down, and the hurt limbs; under what
touches a character, whether the game's physics moves the body, and swimming.

Every text comes from the add-on's catalogs (`mmdhl.active.*`, `mmdhl.physics.subtab.active`), in the seven
languages.

The status line says that the engine is running only while it is (`MMDHLActiveAwake`): on, with nobody there, nothing is loaded yet.
