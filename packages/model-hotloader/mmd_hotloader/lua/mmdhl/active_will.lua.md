# active_will.lua

Server part of the Dynamic Active Ragdoll ([active.lua](active.lua.md)), `mmdhl.active.Will`: hostile means hostile (ADR 0563). A
character that hates a player wants him from the moment it is there until one of the two is dead.

| When | What |
|---|---|
| As an NPC, about three times a second (`Will.Want`) | The nearest living player it hates within 9000 units (2500 when he sits in a vehicle) is its enemy; it is told where he is, every second while it sees him, every 2 s behind a wall; it is in combat; without a weapon it goes for one that lies within 900 units; a soldier has the game's "pressure" tactics |
| It stands about | In an idle schedule for 0.3 s, or in any other without a step (read from where it was: the game gives an NPC that walks no velocity), a shot, a blow or a reload for 0.9 s: it strikes within 72 units, fires when it sees him and is armed (comes after him when no shot came of that), else comes after him. Where it does not see him and nothing came of it, it is asked half as often each time, up to 16 times as seldom (a search for a way that does not exist is dear) |
| Its body is the engine's | Its waits are 0.3 of a friendly one's (`Will.Haste`): how long it stays in the engine's hands, how long it lies; it rests only under a third of the "wounded" share; no hand on the wound, no coda; its gun stays on the player while the way there is free (`Will.Target`, [active_weapon.lua](active_weapon.lua.md)) |
| Itself again (`Will.Returned`) | In combat before it may move, and it attacks with its next look, a sixth of a second later: its own first thought is to take cover |

Nothing of it while `mmdhl_active_ragdoll_hostile` is 0, `ai_disabled` or `ai_ignoreplayers` is set, or for a player with `notarget`.
The player it wants weighs more with it than anybody else (`Will.Weigh`: the game's own list of whom it hates, priority 99; as it was
again when he is no more, or when this is switched off), so the game keeps him for its enemy by itself. Whoever hurts it from nearer
than 0.35 of the player's distance is dealt with first, for 4 s (`Will.Struck`). What a friend of its fires does nothing to it while it
is after a player (`Will.Friends`: the game's capability for that): soldiers in no squad shot each other in the back.
One that turns its back on him and runs for cover, no further than 900 inches from him, comes round again after a third of a second, at most
every 2.5 s (`Will.Flees`): it reloads where it stands when its gun is empty, fires when it sees him, else goes for him. Not when it runs
from a danger it has heard, a grenade. One that somebody else froze (a flash grenade, a tool), a
script, a dance and a spawn that is not drawn yet ([seen.lua](seen.lua.md)) are left alone. It fetches only weapons an NPC can use
(`Will.Usable`: Sandbox's list for them, where add-ons put theirs too), and what its class does standing, a grenade or an energy ball, it
is let finish, for 3.5 s.

`mmdhl.active.Hostile(ent)`: whether an NPC, or the body that stands in for one, hates a player. Also while the switch is off (the
life layer asks it: anger instead of pain).

Test: `hostile_will` in [hotloader_active_harness.lua](../../../../../tools/tests/hotloader_active_harness.lua.md).
