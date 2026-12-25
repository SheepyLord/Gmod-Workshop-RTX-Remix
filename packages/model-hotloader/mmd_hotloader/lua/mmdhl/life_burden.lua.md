# life_burden.lua

What bears on a ragdoll of the Model Hotloader: somebody who stands on her, a crate, a car, another body. One answer for everybody who
wants to know, whether her own muscles, the Dynamic Active Ragdoll or nobody moves her, alive or dead (ADR 0564). Server only.

`mmdhl.life.Burden(ent)` returns nil, or a table that is hers until the next call:

| Field | What |
|---|---|
| `by`, `kind` | who or what: `'player'`, `'npc'`, `'thing'`, `'vehicle'` |
| `body` | her physics body (0 to 17) it is on |
| `mass` | kg; `frozen` is true for a thing that cannot be moved |
| `since` | `CurTime()` when it began; a step or a hop of 0.4 s is still the same visit |
| `at` | the middle of the foot, or of where the thing touches her, in the world, new at each call |

Under two she has the heavier one; of two alike the one that was there first. Things under 10 kg are not felt, nor what she lies on.
A thing that has fallen asleep on her says no more of what it touches: it still lies there until one of them wakes.

Hook `MMDHLBurden(ent, burden)` when it begins, with nil when it is over.

Nothing runs by itself here, and it does not ask for the layer's switch: an answer is good for a tenth of a second, and whoever asks
keeps it going. With the layer on, [life_server.lua](life_server.lua.md) asks for whoever a player stands on, and for two seconds for whoever something of ten kilograms or more
has come against (her body's own collisions tell). An answer costs one look
at each player and one search of the space she lies in; the contacts are read only of a heavy thing found there.
