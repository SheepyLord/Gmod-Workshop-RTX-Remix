# 0572. Every effect has a switch a player finds

- **Status** Accepted 2026-12-24, in the round "alive": the user's "make sure the effects are adjustable, like
  allowing user to disable the wetting effect when objects are in water".
- **Scope** RTX Water (`cl_options.lua`, `cl_wet.lua`, `cl_menu.lua`), the glass add-on (`shine.lua`), the Model
  Hotloader (`secondary_water.lua`), the companion (`renderer_options.lua`, `nativeloader_effects.lua`, the guide).
  Package only.

## Context

- What gets wet had no switch and went by the splashes' one. Foam, wet shores, rings, the light under water, light on
  smoke, light through glass and lamps in mirrors were options of the renderer that only its developer menu showed.
  Glass could not be turned off.
- Remix keeps its options in files of its own, and its menu's Save Settings keeps whatever was set by then, by Lua as
  well. Foam that was off on a page of ours while somebody saved a DLSS setting there would have been off in every
  later game, with our page saying 100.
- The game's check box with a label hands `SetEnabled` on to nobody: rows meant to be grey looked and worked like any
  other.

## Decision

1. **One number for each effect**: percent, 100 as made, 0 off; one or a plain switch where more makes no sense.
   Whoever makes the effect asks for it where it is made (`RTXWater.Share(id)`). A large switch over all of the
   water's answers 0 for each and leaves the player's numbers alone, so neither a restart nor a reset in between can
   lose them.
2. **Off is off, at once**: what is wet is dry in the same moment, slots go back to the renderer, no hook, timer,
   message or question to the engine is left of it.
3. **How strong is not how wet.** An amount says how wet a place is; half of it would look half dry. The strength and
   "Darker when wet" are the renderer's own (`rtx.gmod.wetStrength`, `rtx.gmod.wetDarkness`). For a renderer without
   them the amounts are multiplied by the share to the power 1.5, because its look is dark in full from an amount of
   0.62 on.
4. **Options of the renderer go through one module** (`renderer_options.lua`). What no page ever changed is not
   written: what somebody saved in the Remix menu stays theirs. What a page did change is written at each map's start
   from then on, at its default too.
5. **Where the thing is, there is its switch**: all water on RTX Water's page, all glass on Glass settings, all of the
   characters in the library's Physics & Performance. **New effects**, at the top of the RTX Remix tab, has the large
   switches once more, in the order of what they cost, in the words of those pages, with a button to each, and one
   button that puts every setting back to how it came.
6. **In the width the menu has.** The spawn menu's right column is 460 pixels on any screen until somebody drags it,
   274 of them a page, and add-ons enlarge its letters for a 4K screen. `i18n.PreparePanel` gives every slider, list
   and button of the tab a row that stacks when it has no room side by side (`panel_rows.lua`), reckoned in heights of
   its own letters. A page is judged in that width, beside such an add-on, never in a column pulled wider.
7. **100 percent is the renderer's own default.** Whoever touches a slider and puts it back gets what everybody else
   has. The pages' numbers and the defaults in `runtime/patches` are compared by a test, because they drift: the wet
   shore's reach went from 4 units to 2 while its page still said 4.
8. **Tests instead of lists.** `test_effect_settings.py` lets the shipped pages build themselves, touches every
   control and presses every reset button: a setting needs a control, a text in every language, a default in its range
   and a way back from every page that shows it. A new one without them fails; the few that are not for players stand
   there with a reason. `test_effects_rest.py` finds what hangs on every frame, tick or sound and is never taken down.
   `test_rtx_water_options.py` finds a switch that nobody asks: a control that moves its setting proves nothing about
   who listens.

## Consequences

- An option that a page changed once belongs to the page: a change of it in the Remix menu lasts until the next start.
  The water's large switch is a change of all its effects; what stood in Remix's menu before cannot be given back,
  because Lua reads none of its options.
- Repairs are no settings for players (`rtx.gmod.solidGlass`, `rtx.gmod.water.refractedMotion`): without them
  something is broken again.
- "Light on smoke, dust and spray" off means dark smoke, as before the round; the page says so.

## Alternatives considered

- **A large switch that sets eight others and remembers them**: a restart, a reset or one slider moved in between
  loses the player's values.
- **Putting the renderer's options back when a map ends**: the next start would not know what to write, and Save
  Settings in between keeps what it finds.
- **A list of all settings kept by hand**: it would be right today.
