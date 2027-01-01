# active_drive.lua

[ADR 0753](../../../../../docs/decisions/0753-balance-in-the-support-frame.md) adds measured support
and a bounded release. The server includes [active_support.lua](active_support.lua.md) here.
`Before` passes the optional support velocity to `Sync` after the observation masks.
For a calibrated free stance, the next argument reports whether either
sole has an actual contact. A hold, observation, change of leg policy or
transfer out of hosted control discards that calibration. See
[ADR 0783](../../../../../docs/decisions/0783-require-sole-contact-before-adding-height.md).
After both soles lose the floor it requests a fresh terrain sample and, on continued loss, a fall.
`Collide` reports the individual physical contact to the burden and landing owners before the impact filter.
The temporary masses preserve custom buoyancy ratios. A frozen joint on an existing ragdoll remains frozen.
For Source leg contacts the effective mass includes both length conversions between an inch-based
lever and impulse and the [local inertia](https://wiki.facepunch.com/gmod/PhysObj:GetInertia) in kg m².

`Hold` uses the selected body's local point throughout. Its centre follows the chord of a suspended
turn, with bounded acceleration and the player's pull strength. A supporting foot or palm reduces
the gravity compensation. `After` lets a manual rest keep the physical grip without driving the
limbs. Turning the setting off or ending a hold ends the associated grip ownership.

`mmdhl_active_ragdoll_leg_self_collision` selects Delirium’s internal leg contacts (`2`, default), Source pairs (`1`), or Off (`0`). A live change preserves the held bone and its pose. The drive waits for intersecting hulls to clear before enabling Source pairs and refreshes colliders after transferring a touching pair back to Delirium. A level upper-body grip allows the native step to rise, then limits excess common upward velocity. A suspended or frozen character keeps neck support as its limbs tire.

`StandingRoom` checks generated arm targets once per driven bind. It tests the configured
contact pairs and actual convex hulls in model space, then finds a small outward turn
that clears an overlap within the authored shoulder range. It leaves clear arms and
the actual bodies alone. The separate `FitSpawnArms` step still checks newly created
NPC carriers. See [ADR 0773](../../../../../docs/decisions/0773-leave-room-for-the-forearms-in-the-generated-standing-pose.md).

The fitter supplies ordered polygons, including quadrilaterals and larger faces.
Clearance uses one outward plane per polygon and its perimeter edges. Every
zero-based index must be valid. A collinear first triple does not discard a
face with area, and an invalid face cannot leave a partially usable hull.

Both leg solvers can receive a Source pose with the arm already inside the thigh.
Only explicit Leg Off or the authored contact rules exclude those pairs from consideration.
`CollisionProfile` checks the pair list before admission. Repeated arm checks share a lookup.
The search checks for a legal window between samples, even with both samples beyond opposite
stops. An unknown shoulder range leaves the generated target alone. The incoming NPC's
actual swing uses the available range and preserves existing velocities. If it cannot
clear, the joint stops at the available bound and collision remains enabled.

The driven body of the Dynamic Active Ragdoll
([ADR 0310](../../../../../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md)):
on by default since ADR 0578. The server's alone: [active.lua](active.lua.md) includes it past its client part and
calls it, and nothing here runs by itself (no hook of its own, no timer). It is never sent to a client.

Until the fourth round the ragdoll that shows a body the engine moves was placed where the engine had it, with its
motion and its collisions off. Only the engine's own world stopped it (a patch of sampled ground, boxes on the
walls), and what that world did not have, the body went through. With `mmdhl_active_ragdoll_drive` at 1 (the
default; 0 places the body as before) the ragdoll is a simulated one, the game's own, and this file is the loop
between it and the engine:

- **`D.Begin(st)`**: the game's physics has the body from here on. The module's `Host` puts the actor in the
  engine's FOLLOW mode; each of the 18 bodies gets its motion and collisions on, the game's gravity and damping off
  (the engine's are in what the bodies are told to do), the weight of the engine's parts that ride with it
  (`N.Masses`), and the self-contact flag for its collision owner. What it changed is kept in `st.keep`. The ragdoll gets a
  `PhysicsCollide` callback (`D.Collide`) and a custom collision check, which
  [active_body.lua](active_body.lua.md)'s `ShouldCollide` answers.
- **`D.End(st)`**: everything is put back (weight, gravity, damping, the flag, the callback) and the actor leaves
  FOLLOW mode. The body moves on as it moves.
- **`D.First(st, velocity)`** tells the 18 bodies of a ragdoll that was just made and let go how the whole of it goes, and
  `recall` tells them once more. The first step the game's physics takes with such a body keeps only what it was told in that tick: a
  runner's 213 units a second were gone between two ticks, and of a blow in every fourth case all of it (26 of 26 take-overs in a
  session of the test game). What was told last and the time before (`st.first`; `D.Told`, after the engine's word and after the
  muscles' in [active_muscles.lua](active_muscles.lua.md)) is kept for `D.FIRST` seconds; when what the bodies have is nearer to the
  difference of the two than to the last, the one before is added again, once.
- **`D.Before(st, now)`**, before the engine's step: `D.Read` takes the 18 bodies as the game's physics left them
  (place, angles, velocity, spin: 216 numbers) and the module's `Sync` hands them to the engine. What `Sync` returns
  is kept for reports: `st.gameFelt` (the changes of momentum the game's physics made against what was asked, N s),
  `st.gameWhich` (the body that got the most) and `st.gameFar` (how far the game kept a body from where it was
  sent: the hips from their place, any other body from its joint; for a body taken to a pose, from its place in the
  pose). `active.lua` reads `st.gameFar` to tell a get-up that something blocks.
- **`D.After(st, dt, target)`**, after it: the module's `Lead` says what each body is to do in the game's next
  step, and each gets that velocity and spin (`SetVelocityInstantaneous`, `SetAngleVelocityInstantaneous`). Never a
  place: a body the game's physics stopped stays where it stopped, and the next `Sync` takes it from there. A body a
  tool froze is left frozen, and the engine takes it as held. `target` is a pose to take the bodies to instead of
  the engine's own (a get-up's clip, a blend), at the slower `D.TRACK_V` and `D.TRACK_W`.
- **`D.Sync(st, on)`**: whether the engine takes its parts from the game's bodies each tick (`true`), only looks
  (`false`: it holds every part on a motion of its own, a get-up's clip), or takes them from a time on.
- **The physics gun's hold**: with `st.drag` set by `sv_active.lua` (`body`: which of the 18, `at`: the held point in
  that body's frame, `to`: where the gun has it), that body is given, after the engine's word, the velocity that
  takes the held point to the gun's (`D.HOLD_RATE` of the way a second, at most `D.HOLD_MOST`, or `st.drag.most`
  when `active.lua` asks for a slower pace; along the ground only when `st.drag.free` is set, up and down keeping
  the engine's word) and `D.HOLD_SPIN` of its spin. The game's joints carry the rest of the
  body along, as they carry any ragdoll's (`D.Hold`). `D.Held(st, on)`: held off its feet, a character is its own
  muscles' ([active_muscles.lua](active_muscles.lua.md)) and the engine rests; let go, it gets a fresh agent as it hangs,
  finds its feet if it stands and breaks its fall if it does not. A character that is on its feet is held by the same hold,
  at a pace it has a chance at, and is told nothing: it keeps its balance
  ([active.lua](active.lua.md)'s `gunHold`, `gunCarry`, `gunMode`).
- **`D.Grip(st, body)`, `D.Ungrip(st)`**: while the physics gun has a body, it weighs `D.GRIP_SHARE` of the
  character (the engine's parts' weights), or its own weight when that is more, and what it weighed is kept in
  `st.grip`; one body at a time, and `D.End` lets go of it with the rest. A hand of a third of a kilogram was 1.2 m
  from the beam's end it was carried by; at a fifth of the body every body was within 0.11 m (the module's trials).
- **`D.FloorMotion(st, on, slides)`**: a body that lies: the game's physics and the floor have the trunk, its limbs are
  its own muscles'. `slides`: the engine has it again and goes on from how it is, so it gets a fresh agent: when it goes
  on falling, and before a get-up, whose clip otherwise began from the pose the engine last knew.
- **`D.FreeArms(st, on)`**: while a get-up's clip holds every part, its arms pass its own body (an arm caught under the
  trunk stopped the whole get-up).
- **An arm inside the body** (`D.ArmIntersects`, `D.ArmLater`, `D.RestorePendingArms`): hosted, the collarbones and upper
  arms pass the trunk, so one can be inside it when the body is given back. Told to collide at once, the game threw that
  arm out at 12,000 degrees a second and the body turned over (a hurt character put to rest, in the game). Such an arm
  goes on passing the trunk and is looked at eight times a second until it is clear of it, as crossed legs are
  (`D.LegsIntersect`), and not at all while the body sleeps. A body taken again meanwhile is first put as it was made.
  A look is arithmetic on the hulls' plain numbers and on each body's place, read once (`D.Places`): asked of the game
  corner by corner and plane by plane, one death cost up to 106,000 calls of the game in its tick; now some 700, and
  4,300 at the first of a model.
  Clear means a gap of `D.CLEAR` (0.04 inches): what is inside by any little the game throws out (in its records four of
  five arms given back between 0 and 0.18 inches deep, none of eight with a gap).
- **The neck** of a held or hit body goes toward who has it, who hit it, the wound or the floor (further round than a neck
  goes: as far as it does, and there as high as whom it looks for); the head rights itself up
  to `D.NECK_ROLL` degrees when the body hangs askew. `D.Neck(st, dt)` turns it for a body the engine leaves alone (held off
  its feet, lying), the chest taking the opposite. For one the engine balances `D.NeckWant(st, dt)` only says the spin the
  head is to have: it goes into the module's `Lead` as a motor, and nothing else is moved for it.
- **`D.Collide(st, data)`**: what one of the bodies met (not the ragdoll itself) goes into `D.touches`, at most
  `D.MOST_TOUCHES` a tick, with the other thing, its weight, how fast the body itself came and where; `active.lua`'s
  `met` takes and empties the list each tick (a prop that hits hard hurts, a long fall hurts).

## What is exchanged

The engine keeps of a body where its hips are and how they move, and how every part is turned and spins: it joins
its parts again from the hips at each step. So that is what `Sync` takes from the game (the hips' velocity and each
body's spin as the game's physics changed them, a body's turn where the game did not turn it as asked), and `Lead`
asks the same of the game's bodies through the game's own joints: a spin for every body, a velocity for the hips, and
for each limb the velocity its joint in the game has. What is asked is then always a motion the game's ragdoll can
make, and its physics adds what only it knows: the map as it is, props, players, vehicles, a joint's range, the
physics gun. The module's `bridge.rs` says why (`sync`, `lead`): the first version of this loop also sent every limb
to a place of its own and took every limb's own change of velocity, and a body that lay on the game's floor never
came to rest.

## Constants

| Name | Value | What |
|---|---|---|
| `D.MOST_V`, `D.MOST_W` | 1200 in/s, 2400 deg/s | The fastest the hips are sent and a body is turned |
| `D.CLOSE_V` | 30 in/s | The fastest a joint the game has let come apart is drawn together and the hips are put right |
| `D.SETTLE_W` | 360 deg/s | The fastest a body is turned to where the engine put its pose right (an elbow onto its hinge), over the motion it had |
| `D.TRACK_V`, `D.TRACK_W` | 260 in/s, 520 deg/s | The same for a pose that is not the engine's own physics |
| `D.NECK_HOLDS` | 4000 deg/s, a second | What the neck of a carried body can do beside bearing its head. The head's weight at its distance from the top of the neck is borne by the chest, and a turn is paid for at that distance; with neither, the head sank into the corner of its range and stayed there |
| `D.NECK_ROOM` | 9 deg | How far from the end of the neck's range its goal stays |
| `D.TRACK_SOON` | 0.08 s | How soon a body is to be where a get-up's clip has it (`D.Soon`; drawn in over the first half of the blend to its standing pose). Told to be there in the next tick, it shook against all it touched: pushed back in one tick, thrown forward in the next |
| `D.GATE_V`, `D.GATE_W` | 0.05 in/s, 0.5 deg/s | The least change by the game's physics the engine is told of |
| `D.SAME_PLACE`, `D.SAME_TURN` | 0.02 in, 0.1 deg | How near where it was sent a body is where it was sent |
| `D.HOLD_RATE`, `D.HOLD_MOST`, `D.HOLD_SPIN` | 14 /s, 1200 in/s, 0.5 | The physics gun's hold |
| `D.GRIP_SHARE` | 0.2 | What the body the gun holds weighs, of the character |
| `D.CHAIN_SHARE` | 0.05 | Of the grip's inertia, what the arm between the held part and the chest has at least: all of a body hangs from a collarbone and an upper arm with next to none of their own, which whirled in their joints |

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(scenarios `driven`, `lasting`, `proposals`); the loop itself, against a made-up game with joints, by the module's
`tests/hosted.rs` ([delirium/native](../../../../../delirium/native/README.md)).

`D.Pending()`: whether anything is still to be put right on a body that nobody drives any more (its speeds for half a second after it was let go, its
legs' and arms' collisions): active.lua does not sleep before that is over.

The contact callback ignores an invalid physics handle. Its body lookup
skips retired slots before comparing a live limb with the reported one.
