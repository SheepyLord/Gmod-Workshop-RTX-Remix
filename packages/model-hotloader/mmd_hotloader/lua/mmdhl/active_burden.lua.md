# active_burden.lua

Server part of the Dynamic Active Ragdoll ([active.lua](active.lua.md)), `mmdhl.active.Burden`: somebody stands on her, something lies on
her (ADR 0563). Who or what, on which part of her and where the foot stands says the life layer (`mmdhl.life.Burden`).

Whoever lies there and lives wants it off. The breath goes out of her and her head comes up to see who it is. Then come bouts of 1
to 1.6 s with pauses of a third of a second to a second, no two alike: a hand, then both, go to the ankle that stands there and push; one knee
comes up clear of the floor while the other heel pushes; the half of her trunk that is not held down rocks about her length. After two
or three of them (a hostile one after fewer) she throws herself to the side the foot is nearer to and that is free, and a player
stumbles off that way, an NPC too, a thing slides down as far as she can move one that heavy. A second later she gets up. One who is
badly hurt holds the foot and gives up after three bouts. The dead do nothing.

**The throw.** A player and an NPC go one way and she rolls the other; for that moment the two do not touch, or the game would leave him
standing in what he stands on. **Whoever does not go** (a player who is to feel nothing, `mmdhl_active_ragdoll_push` 0, one in a corner, a
thing of more than some 180 kg, one that is frozen, or one that lies on her again within 12 seconds) stays where he is, and she comes out
from under him: the two do not touch for that long (the ragdoll's collision
group, or the thing's owner), he sinks to the floor, she rolls away at 62 inches a second, and they are solid to each other again when
nothing of her is in his place any more.

| Function | What it does |
|---|---|
| `Burden.Load(state, now)` | What bears on a body now, or nil: not its own NPC or weapon, nothing for a dead one; what she threw off counts until the throw is over |
| `Burden.Press(state, now, dt, load, share)` | One step of the struggle for a body whose muscles are ours ([active_muscles.lua](active_muscles.lua.md), kind `lie`); `share`: of her health |
| `Burden.Over(state)` | It is off her: she gathers her knees and arms (1.3 to 2 s) and gets up where there is room, or crawls there |
| `Burden.Tick(now)`, `Burden.Together(state)` | Ten times a second while somebody is on the way out; the two are solid to each other again |
| `mmdhl.active.Shove(player, direction, strength, off)` | Lets a player feel the ground move: a sway of the view and some inches, from 0.55 a stumble of at most 125 units a second with a hop of 18 inches. As strong as `mmdhl_active_ragdoll_push` says (0: nothing, and the answer is false). Also for the plain ragdolls of the life layer, and while the switch is off `off`: the ragdoll he stands on when nobody drives it (the life layer's): from 0.55 the two do not touch until nothing of it is in his place |

A character that is stepped on while it lies as the game's own ragdoll is taken by the engine for it when there is a place; without one the
same muscles work on the game's ragdoll. Nobody gets up under a foot. Add-ons: `MMDHLActiveThrewOff(ragdoll, who, moved)`.

Test: `stood_on` in [hotloader_active_harness.lua](../../../../../tools/tests/hotloader_active_harness.lua.md).
