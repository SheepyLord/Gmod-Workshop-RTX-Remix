# 0552. What breaks glass goes on, and blasts reach down a street

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The glass add-on's `damage.lua`, `server.lua` and `debris_bullets.lua`. Package only. Extends
  [0074](0074-glass-contact-and-quiet-map-outputs.md) and the blasts of [0087](0087-glass-shards-and-environment.md).

## Context

A body stopped at a pane it broke; panes stopped bullets until they were gone; only what a blast damaged broke.

## Decision

1. **Bodies keep their way.** Motion before the contact is given back one tick later, less what the glass cost; the
   first contact of a tick speaks for the whole body.
2. **Whoever runs through fits through.** The hole of a player or NPC covers the hull's eight corners as they cross
   the pane, so nothing is left in its way.
3. **A bullet flies on** as a second bullet from the far side with 85 % of its damage, three panes deep and sixteen a
   tick at most, no farther than its reach, and only when its weapon has no callback: `Callback`, `Distance` and
   `HullSize` are given to `EntityFireBullets` only, so they are remembered there. Tempered glass that still stands
   has stopped it.
4. **Blasts break the panes near them and crack those farther off**: the nearest forty within 2.5 radii (1,500 units
   at most), one a tick, never those with a name or outputs. The radius is what the engine or Lua says of the blast;
   what somebody suffers from it only lets one guess, and what is told exactly replaces the guess, up or down. The
   place is the thing that exploded, or the damage's own where a player, an NPC or a weapon is named as the cause; a
   damage without a place starts nothing.
5. **A window the engine owns** (`func_breakable`, [0040](0040-native-map-glass-debris.md),
   [0074](0074-glass-contact-and-quiet-map-outputs.md)) behaves like one of ours: it cracks, and is told to `Break`
   where ours would break, unless its health is more than the wave's strength, so that its outputs, sounds and the
   event stay the engine's. It is left alone when no damage or only a trigger breaks it.
6. **The hook `NLGlassBreak`** tells other add-ons where glass broke, by whom and how much.

## Consequences

- Weapon packs with their own penetration behave as before.
- A hand grenade in one house map with 44 such windows breaks 6 of them (the median over the windows it was thrown
  beside; 16 at most) and cracks the others it reaches, whatever stands near it (worked out offline). A bigger blast
  reaches farther. `rtx_glass_blast_windows` 0 switches it off.
- Not tried in a game: a second player on a real server, other add-ons' weapons on the engine's own windows.
