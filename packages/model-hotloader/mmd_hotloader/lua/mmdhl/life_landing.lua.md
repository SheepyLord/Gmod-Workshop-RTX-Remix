# life_landing.lua

Only the accepted amount of this landing enters a head-faint decision.
Earlier and later contacts cannot be added to reach a damage threshold.
Active listeners receive the landing hook once for measured contact.
Floor animations and assistance alone do not generate a landing.

[ADR 0757](../../../../../docs/decisions/0757-one-injury-per-landing.md)
covers damage from falling and throwing a character against a surface.
The active controller and Life load the same module. It has no console
command, persistent timer, network message or disk output.

## Contact measurements

`mmdhl.Landing.Speed(data)` accepts a [PhysicsCollide record](https://wiki.facepunch.com/gmod/Structures/CollisionData).
It returns approach and sliding speeds in Source units per second, the normal
toward the body and the two pre-impact point velocities. The linear component
comes from each old velocity. The rotational component uses the radius from
the centre of mass and the [local angular velocity](https://wiki.facepunch.com/gmod/PhysObj:GetAngleVelocity)
converted from degrees per second into world radians per second. A separating
contact has zero approach speed. Positionless legacy floor reports can still
supply local feedback. They cannot authorize injury.

On a fixed surface, the server uses `Quiet(data)` to skip unneeded point
calculations. A low reported speed and slow linear motion qualify only
if the support is stationary and both angular speeds are below the
0.1 degree/s threshold used by the point calculation. Invalid vector
components are rejected before they can enter the speed calculation.
A fast spinning limb still needs a matching approach by the torso.

A support can disappear between the physics step and the callback. Its
recorded velocity still counts. A removed prop without enough point motion
data cannot authorize a fall. Explicit world surfaces and old null map
contacts without a support sample keep their stationary convention.
The body index lookup checks both physics handles before comparison.
An earlier retired slot cannot hide a valid later contact.

The sound callback forwards eligible contacts to `Life.Impact` regardless
of the selected bank. Without that callback, `Life.Collided` forwards them.
The active controller reports its own physical contacts through `Contact`.
It keeps incoming props on their existing damage path. `Travel` reuses
the controller and Life movement samples. `Surface` handles a confirmed
sudden stop against the controller’s [sampled world](active_world.lua.md).

## Server decisions

One record follows each actor. A significant approach starts one deferred
45 ms decision. The strongest measured contact wins. An isolated limb swing
is limited by the closing speed of the torso. During the 240 ms allowance
for late callbacks a rebound needs a subsequent approach by the whole
body before another landing can hurt. A real contact can confirm the
return before the controller's next sample. A floor trace cannot reuse
the velocity from before the rebound, including over a change of owner
([ADR 0778](../../../../../docs/decisions/0778-only-a-new-approach-can-cause-a-second-landing.md)).
A pickup, fixed joint, authored pose, abrupt repositioning or superseded owner can
invalidate a pending request.

A different Life actor cannot inherit a pending impact or a game damage
verdict, even when the same active controller still holds the physical
entity. A genuine transfer retains the mind and episode. The original
binding and physics handles need not survive the transfer.

`SettleAccepted(p)` records the strongest confirmed injury so far before
the loose body changes state, transfers control, saves or releases a grip.
It requires a matching positive game verdict. Recording the decision before
applying harm makes recursive saves safe. It returns whether damage was
accepted and an optional list of eligible head injuries in landing order.
It makes no damage request and schedules no response. See
[ADR 0774](../../../../../docs/decisions/0774-preserve-accepted-landing-injuries.md)
and [ADR 0779](../../../../../docs/decisions/0779-keep-the-landing-window-open.md).

An ownership check can itself request a snapshot. While the check runs,
a nested copy sees only the injury already committed to this actor.
Other actors can still settle. A permission callback error clears the
guard and propagates to the caller. The pending landing can be checked
again before its ordinary deadline. After a callback the current body,
controller and health owner must still match and be available. An entity
queued for removal can already be unavailable while still passing
`IsValid`. A retired former carrier does not block an established handoff.

`Release(st,p,ply)` resolves pending loose-body damage and its eligible
head decisions before recording the thrower. A nested release during
settlement returns false. A superseded player, grip or actor also cancels
the release. A faint on the same body keeps the physical release valid.

Copying leaves the original deadline intact. A stronger contact can
increase this landing’s total once the corresponding owner approves it.
Life accounts for the decay of its earlier contribution. A controller
taking over the same actor can receive one request for the outstanding
difference on its own health scale. A contact on the same joint and
support after takeover cannot increase the injury. A different joint
or support can. The original fall verdict still takes precedence.

An actual departure and return can start a second landing before the
first timer runs. Each keeps its own verdict and deadline. The first
verdict for a winning contact can arrive up to 20 ms past the contact
window if the timer is still pending. This includes a stronger contact
admitted inside the 45 ms window after an earlier approval or veto.
Equal, weaker and late contacts cannot reopen the decision.
The first matching verdict belongs to the measured
impact even during upward recoil. A later report after separation can
precede either a returning body or another limb of this landing.
A measured return gives the report to the new flight. A limb that
arrives while the body is still recoiling keeps the report in this
group, including a veto.

Between a stronger contact and its verdict a copy can include only the
earlier confirmed measurement. This also applies to a head decision
when both callbacks share a simulation time. A veto prevents any
increase. Pending contacts and support masks expire with their groups.

## Multiple game reports

For explicit falls on one loose actor, keep the highest approved amount
and its attacker together. Later equal or smaller approvals cannot
reduce the charge or change who must pass the permission check. A
refusal of a new winning contact blocks its pending injury. A refusal
on a measured weaker limb leaves the earlier winner intact. A copy
keeps the injury already recorded when it was taken.

Life can start one landing and witness response for this group. If a
copy silenced the first response, a larger approval can still produce
it. Later increases can change the amount after delivery. During
recoil, an ambiguous report can wait for the original timer to confirm
a second flight before [Life](life_server.lua.md) delivers its response.
That response still uses the usual actor, episode and strength checks.

When the timer runs late, only the first matching verdict for an
unanswered winner admitted within 45 ms can change a prior charge,
up to 65 ms from first contact. After the timer has closed the group,
a separate game fall can produce its own reaction. It cannot change
the completed injury. A new measured approach has its own decision.

A limb moving without the torso can still produce local sound. During
an open measured landing, it cannot trigger another generic landing
on the same support face. The support must match, the normals must
have a dot product above 0.99, and the contact must be within two
Source units of the support plane projected by its measured velocity.
Other supports, walls, incoming props and later touches retain their
local feedback.

[FallDamage](active_model.lua.md) takes approach speed, reference health and the
host’s impact scale. Its 460 to 860 range uses a smooth start. For a rigid
torso at a scale of one, 600 units/s costs about 27% of full health. The
head factor is 1.16. A foot gives a factor of 0.87, or 0.76 for an upright
controlled brace. Known soft materials and supports free to move absorb a
share of the impact.

The server checks the [post-damage verdict](https://wiki.facepunch.com/gmod/GM:PostEntityTakeDamage).
A linked NPC owns its health, including while the active controller is off and
Life retains its sleeping or passive carrier. A driven library ragdoll uses the controller’s
health. A living undriven ragdoll adds accepted injury to Life harm on a
100-point reference scale. `mmdhl_life_mortal` sets that actor’s fatal
threshold. `mmdhl_active_ragdoll_impact` scales requested landing injury for
all three. The passive response threshold excludes landing injury.

The optional Life trace reports `landing` / `impact` events with episode,
first and selected body index, speed, sliding speed, support speed along
the normal, gain, requested damage, amount and outcome. The before and after
fields describe health for an active actor and cumulative harm for a free
ragdoll. An early decision and a later increase share the same episode.
Each amount reports only that step’s contribution.
[Tests](../../../../../tools/tests/test_character_impact.py.md)
use the game’s Lua interfaces with generated bodies.
