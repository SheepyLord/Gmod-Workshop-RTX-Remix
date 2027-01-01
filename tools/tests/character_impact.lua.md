# character_impact.lua

[test_character_impact.py](test_character_impact.py.md) inserts these cases
at the dispatch point of [the Life fixture](hotloader_life_harness.lua.md).
The cases build their own temporary characters, collision reports, moving
supports and damage handlers in memory. They use the active model and landing
module. The assembled package also exercises the actual Life contact and
post-damage hooks, including the reversible head decision when present.
The fixture also keeps one NPC as health owner on a retained carrier.
The rebind cases replace the actor between a contact and its deferred
callback, and include a real transfer back to the same NPC. Use the
assembled Life server for the contact and grip cases.
The ownership cases run both arrival orders of a real game verdict and
a measured landing, then advance the clock to detect stale cues and
duplicate damage. Removed support cases use the recorded velocities
from the physics step. The physics handle fixture raises on a comparison
with an invalid slot and still requires a real torso response.
Head cases exercise the real Life decision on copy and active handoff,
then confirm a silent shutdown and veto.
The transfer case replays the ordered foot and shin reports, incoming
velocity and small rebound measured across a takeover. The return cases
distinguish a new approach, a physical root or foot contact, a fresh
release and a moving support.

The window cases put a copy or takeover between a foot and a harder
torso or head contact. The simulated controller records the requested
difference and the health change after the game accepts, scales or
rejects it. A repeated foot on the same support checks map aliases and
the effect of changing controller. A separate floor remains eligible.

Two measured approaches within 40 ms exercise overlapping timers and
both orders of the return contact and its verdict. One case takes a
copy between those callbacks. Another delays a due timer while the
first post-damage verdict arrives. The timing matrix moves a stronger
contact from the initial step to 40 ms and delays its verdict until
just before the timer. It checks both verdicts in either direction,
same-strength and weaker contacts, an answered winner, upward recoil,
shutdown, the 45 ms ranking limit and the 65 ms report limit.
The recoil case delivers the first
fall or crush verdict during upward motion and checks a copy, takeover,
shutdown and veto before the timer. The late-limb case checks both
report orders and all four combinations of acceptance and refusal for
a foot followed by a stronger torso contact. It also takes a copy
between a head contact and its verdict during the same simulation step.
The seeded two-head case uses the
real decision function and checks the order through copying, takeover
and shutdown.

The permission cases bound recursion explicitly and perform nested copies
of the same actor and another actor. A provider can deny damage, fail,
hand control to another owner or queue removal of a still-valid entity.
The NPC case also retires a former carrier after a genuine handoff.
The release cases check a head decision and invalidation of the grip,
player, generation or controller while resolving the hit.

Fall upgrades count landing and witness callbacks separately from damage.
The rotation cases use a 12-unit contact radius and a 50 radian/s spin,
then reverse the spin, remove the torso's approach or provide invalid
motion. The fixture alternates invalid and valid samples in a hot loop
to check both the quiet-contact shortcut and the full point calculation.

The report series permutes all eight delivery orders for three contacts
and copies after the first, second, both or neither. It compares the
greatest approval, its attacker, a later veto on a weaker or stronger
limb and a head response. Longer sequences include an earlier approval
just before contact, rising and falling amounts, and unconfirmed recoil.
Return cases check local responses, care and event writes on both sides
of the damage tick. A softer return still goes through Life's ordinary
reaction filter. The ankle case compares the same support, a step,
another surface, a wall, an incoming prop and an expired group.
No files or game settings change.

Each case advances a simulated clock and asserts the actor’s resulting
harm, recorded owner or contact speed. The harness reports a PASS line on
success. An assertion fails the Lua process.
