# life_body.lua

What a plain ragdoll's muscles want (`mmdhl.life.body`,
ADR 0532): poses given as anatomical joint angles,
each coming, holding and going in its own time, mixed into one wish for each joint. The dynamic joints
([anatomy_model.lua](anatomy_model.lua.md), `A.Step`) turn the wish into moments between two bodies inside the physics step, so a muscle
can pull a limb and never push the body about. Arithmetic only; it needs the dynamic ragdoll joints to be on.

- `B.CHANNELS`: the 26 angles that can be moved, each with its newton metres a degree and the most it gives, for a 70 kg adult (the
  joints scale them to the ragdoll and to the game's gravity). They are about two thirds of a person's, and a pose uses half of that:
  enough to hold up a head (5 N m), an arm (7 to 10) or a thigh with the knee bent (30 when level), never enough to stand.
- `B.POSES` (curl, guard, tuck, brace, duck; carry, reach, search, upside and pull for one who is held up; sit; knee, lay and settle at ease; hug
  when cold; twitch at the end), `B.Mirror` (left for right), `B.WOUND` (the hand to the place, by where it is), `B.JERK` (away from a blow, on
  top of how she lies at that moment).
- A muscle pulls the harder the farther the joint is from the wish, up to its most. A small wish is therefore a weak one: a hand that should
  lift by fifteen degrees went two. What a layer can say about it: `base` (the angles she has now; the pose counts from them), `lead` (the
  wish goes from `base` to the pose over the time the pose rises, at full strength from the start: a movement on purpose), `back` (there and
  back again: a nerve's jerk), `stiff` (how many times harder for each degree), `over` (how many times the usual most; 1.5 is all a person
  has), `shake` (a fine tremble, degrees).
- `B.Lies(A, body)`: how far her front and her left side point up.
- `B.New()` makes one ragdoll's muscles; `B.Play(b, now, name, how)` starts a pose or takes the running one up again; `B.Let` lets go;
  `B.Head(b, ...)` is a wish that stands while it is renewed: the head goes after what she looks at, by `B.HeadAngles`, which gives the
  neck's bend, tilt and turn for a direction in the world and how well she can reach it.
- `B.Step(b, now)` works the layers out (at most six) and says whether anything pulls; `B.Moments(plan, b)` adds the pull to the joints'
  moments. Past the most a muscle gives it does not stiffen the joint.

- `B.ARM_REACH` caps the combined forward and outward arm swing at 110 degrees after layers blend.
  A relative flinch and an existing pose share this limit. Reaching for a hand and swimming use a deeper
  elbow bend, keeping the shoulder lower.
- `b.stands`: the wish has not changed for `B.STANDS` (1.2) seconds, more strength or less aside. The ragdoll may then come to rest and
  sleep with it: a body that sleeps keeps the pose the muscles gave it. A new pose or a turned head ends that at once.

A ragdoll whose muscles want nothing costs nothing here and rests as before.

## Recoil and fading pulses

`B.Play` accepts two optional factors from [the movement plan](life_last.lua.md). A `recoil`
layer gives up its strength during the return so it cannot hold a falling body at the starting pose.
A positive value adds a smaller bend before the limb settles. For a repeated twitch, `echo`
is the next pulse's size relative to the previous pulse. The layer reuses the first pose and
starts at the current displacement in that smaller range.

The movement measurement ends when the layer expires. The next act can use it to avoid a limb
pinned beneath the body. Mirrored poses use weak keys so the cache can release per-hit offsets
while retaining shared pose templates.

## Releasing a motor request

A direct recoil can identify the joints nearest the contact in `leading`. Those joints follow the
full onset. The linked joints begin 30 milliseconds later and share the same release deadline.
The existing shoulder limit and the limit on each joint's moment apply to the mixed result.
The nominal target can therefore be larger than the motion the player sees against the floor.

`B.Rest(body)` clears layers, the neck target and transient measurements in place. A pickup,
an expired movement or a switch of ownership can relinquish the motors without moving a physics
object or applying a corrective force. The next request samples the new pose.

`B.ReleaseIntent(body, now, from, mind)` handles an abruptly shortened stage. A reach still in
progress relaxes within 280 milliseconds. It takes its starting angle from the observed pose
when available. Current recoil, pulses and an existing release continue on their own clocks. The joint checks in
[the recovery tests](../../../../../tools/tests/hotloader_motion_recovery.lua.md) exercise this code.

## Releasing a supported limb

`B.ResolvedPose(ent)` asks the current anatomy tracker for a single sample.
`B.Angles(A, st, true)` returns joint angles in degrees, relative spin in degrees per second,
the height of each hand and foot relative to the preceding segment, and whether it already
has a friction contact. The record contains numbers and flags only.

`B.ReleasePose(body, now, mind, from, seconds, kind, act)` replaces a purposeful target with
short-lived support at those angles. Each joint has a separate duration and stiffness.
A bent, elevated knee can yield a few degrees before its strength runs out. An arm already
in contact loses some shoulder support sooner and the elbow can keep supporting it.
The solver supplies damping from the declining spring slope. A large displacement spends
the remaining resistance instead of storing a stronger pull. The limb falls against the
physical support it actually encounters. A fixed limb, a rapidly swinging joint and a
flat resting knee get no new target.

Manual sleep, faint and passive requests use a brief hold without a new movement.
`B.Deferred` allows a newly attached tracker to sample within the original deadline.
`B.Moments(plan, body, frozen)` retires a frozen chain for the rest of the current
request. The optional frozen table is indexed by physics body. A pinned or sore limb
also retires its targets. A new eligible event can use that limb after release.
The functions return the active layer or a false result when no new effort is possible.
They add no timer or independent physics step.

`B.Grip(body, index)` reserves the selected chain and invalidates its cached
motor shares immediately. Passing nil gives up the grip and retires requests
made while held. The other limbs of a mixed reaction continue. The head and
trunk have independent groups. A matching drop can exclude that chain from
the one release pose through the `except` option of `B.Play`.

No pending release starts while the anatomy controller is off. When a tracker
has not attached yet, `B.Expire(body, now, mind, cancel)` can withdraw the
request on the ordinary turn or when Wake interrupts it. A tracker that does
arrive can only use the time left on the original clock.
