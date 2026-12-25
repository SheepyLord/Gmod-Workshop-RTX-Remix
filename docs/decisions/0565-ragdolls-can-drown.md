# 0565. Ragdolls can drown, and be saved

- **Status** Accepted 2026-12-24, in the round "alive": the user's "make ragdolls able to drown in water if their face
  is in water. Design this part of reaction".
- **Scope** The Model Hotloader's `mmdhl/life_drown.lua` and `active_drown.lua` (new); RTX Water draws and sounds what
  leaves a mouth. Package only.

## Decision

1. **The mouth is asked**, a point below and before the eyes, against the water's own surface (`RTXWater.SurfaceAt`,
   else the map's), and only for bodies that lie or hang. The game's own drowning of players stays.
2. **Air for fifteen seconds** (5 to 60), less when out of breath, hurt or timid. From less than half of it on they
   fight in waves; then one gulp, and they are unconscious.
3. **They get their face out by themselves** when nothing holds them: strokes of arms and legs, and a lift that learns
   what they weigh in the water. It is the one place where the layer uses a force from outside, because water pushes
   back at somebody who paddles. In deep water their strength goes within a minute or two; where they could kneel it
   does not, and they crawl on until the water is a hand deep.
4. **They can be brought back** for thirty seconds (0 to 120): out of the water they cough and come to, and the use
   key on their chest three times does it at once. After that they are dead.
5. **Bodies the Dynamic Active Ragdoll has play the same stages**, told by the hook `MMDHLDrown(ent, stage, x)` and
   `Life.Drowning(ent)`.
6. **Every ragdoll floats with its lift shared out as in a body**: the chest up, arms and legs hanging.
7. **RTX Water only draws and sounds it** (`RTXWater.Bubbles`, `Spit`) and answers how deep it is, so that both have
   the same answer in a puddle and in a wave.

## Consequences

- Posed by hand in two places or more nobody swims or drowns. Where nobody knows of water under a mouth it is dry
  land, unless the mouth itself is wet.
- Somebody who sits in a basin stays awake for the physics: three small forces a tick.
- A switch and two sliders (**Drowning**, how long they hold their breath, how long they can be brought back).
