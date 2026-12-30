# capsules.lua

Client. `RTXFluid.Capsules`: a body as capsules, for fire along it ([`kinds.lua`](kinds.lua.md)) and for what is in the smoke's way ([`bodies.lua`](bodies.lua.md)).

- `Of(ent)` -> a list of `{from, to, radius, bone}` in the thing's own frame, the largest first; not to be changed. **People, characters and ragdolls:** their six largest hitboxes, each a capsule along the box's
  longest side that follows its bone. **Everything else:** one line along the longest side of its box, up to four side by side when it is flat or wide. Kept by model, 256 at most.
- `Place(ent, part, from, to)`: where one of them is now, written into two vectors. A body that was not drawn yet has no bone matrices; the bones' positions serve then.
- `Character(ent)`: whether it is a player, an NPC, a NextBot or a ragdoll.

No hook, no timer.
