# 0583. How fine bullet holes are goes by the player's graphics, and the active ragdoll is among the large switches

- **Status** Accepted 2026-12-24: the user's "Set the default bullet hole resolution to 1024, allow down to 512 and up
  to 2048, by user's quality setting (low for 512)" and "Ship with the new function like active ragdoll on by
  default".
- **Scope** The Model Hotloader's `mmdhl/damage.lua`, `damage_ui.lua`, `life_ui.lua`, `active_ui.lua`, the companion's
  page **New effects** and its rows. Package only. Extends [0453](0453-bullet-holes-before-anyone-turns-them-on.md)
  and [0572](0572-every-effect-has-a-switch-a-player-finds.md).

## Context

- The texture of a hole was 512 texels wide for everybody, 1024 by choice.
- Remix tells Lua nothing of the graphics preset it uses.

## Decision

1. **`mmdhl_damage_resolution` is 0, Automatic**: 512 with the graphics preset Low, 2048 with Ultra, else 1024. A
   preset that says nothing of the card (Custom, Automatic, none) gives 512 on the loader's low performance tier and
   1024 otherwise. Any of the three sizes can be chosen.
2. **The preset is the one chosen on the RTX Remix tab on this map**, or what Remix's own files say (`user.conf`
   before `rtx.conf`; read, never written). It is looked at when a hole is made, twenty seconds apart at most, and a
   file is read again only when it has changed.
3. **A part keeps the size it began with**, so nothing is painted anew. Where there is no room, or a renderer does not
   know the size, it gets the next smaller one instead of no hole
   ([0582](0582-faces-that-answer-a-blow-and-finer-holes.md)).
4. **New effects** has a switch for the Dynamic Active Ragdoll, and its button puts that page's settings back as well.
5. **Rows** for the two stages after a deadly hit, for how much the dead answer (percent), for `mmdhl_keep_drawn` and
   `nlsounds_muffler_last`, which had none.
6. **The rows for a narrow column** reach the groups inside a page (Dynamic Toolgun Screen) and the five times of day.
