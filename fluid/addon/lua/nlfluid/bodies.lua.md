# bodies.lua

Client. `RTXFluid.Bodies`: who moves near the matter and takes it along.

- `Look(now)`: twice a second, who is near a source (its radius and 260 units) or a blast of the last 14 seconds: players, NPCs, ragdolls, vehicles and physics props. Not those who are dead, carried, hidden or dormant. Eight places at
  most; those within 200 units of one another are one.
- `Tell(now)`: twenty times a second, those of them that move faster than 20 units a second, the nearest 32. People are two capsules, legs and trunk, or one when they lie or are small; everything else is one along its box. How fast something is comes
  from where it was: the client knows no speed of most things. Something that jumps farther than 400 units was put there.
- `Stop()`: forgets them.

When nobody moves the renderer hears that once. [`watch.lua`](watch.lua.md) calls both, and only while there is matter.
