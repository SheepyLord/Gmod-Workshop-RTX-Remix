# delirium/native

`gmsv_nldelirium_win64.dll`: the Garry's Mod server module that runs Delirium Physics for the Model Hotloader's
Dynamic Active Ragdoll ([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md); its second
round, [ADR 0305](../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md); its third,
[ADR 0307](../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)). A Rust crate,
`nldelirium` (version 0.7.0 from the round of 2026-12-24; 0.6.0 from the sixth, ADR 0330), linked with the engine's own crates (`delirium`, `delirium-data`,
`delirium-sdk`) at the commit [`tools/ci/pins.json`](../../tools/ci/pins.json) names, and with the get-up motions of
the engine's playroom, which the build cuts out of the same commit.

`require('nldelirium')` on the game's server gives the global table `nldelirium`. Its functions take and give
Source's units (inches, degrees, QAngles) and return `false, text` for a problem instead of raising a Lua error. The
caller is the Model Hotloader's `mmdhl/active.lua` (with `active_world.lua` and `active_weapon.lua`), and only
while its switch is on: nothing loads the module otherwise.

## Files

| File | What |
|---|---|
| `Cargo.toml`, `Cargo.lock` | The crate. The engine is a path dependency at `../upstream`, which exists only in the build script's work folder: `cargo` run here as it is stops. The lock started from the engine's own, so its crates stay at the versions the engine was made with; `rayon`, which the engine uses itself, is named for the module's own thread pool, and `bevy_math` and `bevy_transform`, at the engine's versions, for the types the playroom's get-up code is written with |
| `src/lib.rs` | The module's entry points (`gmod13_open`, `gmod13_close`) and the 72 functions of the `nldelirium` table (from the fifth round `Zero` and `RestArms`, which read the zero pose and set the arms' rest, for trials; from the sixth `ElbowFloor`; from 0.7.0 `Pause`, which leaves an actor out of every step while its host moves the body itself, and `GetUpPace`, a get-up's clip at the host's own pace): unit conversion, argument checks, and the catch that turns a fault inside the engine (a Rust panic) into `false, text` |
| `src/bridge.rs` | The engine's side: a body fitted to a carrier skeleton (`Engine::create_body`, with `seat` and the ankles' `drop`), actors (`spawn`, `renew`, `step`, `pose`, `state`), their world (a patch of ground heights; boxes, which stay through a world made again), the engine's reactions (a shot, a blow, a blast, fire, going limp, a leash; from the third round a shot that passes by, a dive, a staged fall, an attacker to look at and point a gun at, a thing thrown), what the game's physics did to a body's shapes (`feel`, `drive`, `masses`), a pull at a part (`drag`), a get-up (`get_up`), a takeover's ease, a standing body's planted feet (`plant`), the pool several bodies are stepped on, from the fifth round the arms at rest every agent made upright is given (`rest_arms`, `zero_angles`), and from the sixth its elbow floor (`elbow_floor`) and every agent's neck recentred at the bind pose (`level_head`) |
| `src/getup.rs` | The engine's get-up motions for one of our bodies: it includes the file the build cuts out of the playroom's `getup.rs` (`../upstream/getup_own.rs`: the stand-in motions, their key poses and four methods), gives it the few names it expects, lays a carrier's body into the motions' space (`Clips::new`), starts a motion from the pose a body lies in (`start`) and gives the 21 parts' places at a time into it, blended from where each part lay (`frames`) |
| `src/lua.rs` | The part of Lua's C API the module uses, taken from the game's `lua_shared.dll` when the module opens; only calls that cannot raise a Lua error |
| `src/math.rs` | Vectors and quaternions as arrays, and Source's angles |
| `tests/body.rs` | The bridge against the real engine with no game: a made-up carrier skeleton comes back in exactly the pose it was taken over in and eases into the engine's own, is not pulled about in its first steps, has its soles where asked, stands, is shot and falls, lands on a patch of ground, is shoved by a moving box; a small character runs on its own clock; a hit in the tick of a takeover, far from the world's origin, pushes as the same hit a second later; its 18 colliders weigh what the body weighs, follow it within 2 mm at the game's tick with no false push, hand a push on to the body, and push nothing once they are gone; a pull brings a hand to its target; a body gets up from its front and from its back with no jump at the start, nothing under where it lay, and stands afterwards; five bodies are stepped side by side; from the third round: a standing body's feet do not creep and a pushed one still steps, a box is a wall (a thin one as a thick one, and in a world made again) and a shot that passes close is felt, the ease lasts as the poses differ, a gun is pointed at an attacker and timed, one that dives goes down at a second near miss, and the staged fall begins only toward an edge, in the world's own axes; from the fifth round its arms rest by its sides with the elbows bent, bend further when it is pushed, and a fresh agent's do too |
| `tests/hosted.rs` | The hosted loop (`sync`, `step`, `lead`; ADR 0310) against a made-up game with joints: 18 bodies held together by ball joints at the child bones' origins, as Source's ragdoll has them, a floor with friction, a wall, a hand that holds one body. A body stands and keeps its balance when shot; pushed over, it comes to rest and stays; it is seated on a floor the game has higher than the engine; it keeps to a wall only the game knows; lifted by its chest it hangs in one piece and comes down when let go; a body that fell is led to the get-up's clip through its joints, given a fresh agent and stands under the game's physics again. The first hosted version passed its trials against a game without joints and failed every one of these. And what the physics gun does with a hosted body (ADR 0321), the game holding a point of its chest on a beam's end as `active_drive.lua` does while the engine keeps its balance: it stands while the beam is still, steps after a beam's end drawn 2.5 m off at 1.5 m/s with the point within 25 cm of it, to its side, forward and backward, and loses its feet when the beam goes at 6 m/s or at once, drawn and not thrown at the pace a character on its feet is drawn at (at the hold's own pace the flick throws it); a body the beam lifts is off the ground though the engine says it balances; a carried body set down again stands with a fresh agent, from 5 to 70 cm up. On a support that starts, stops and reverses, slowly or at once, with the game's friction doing all, some or none of each change, a body standing or moving at a pace of its own goes with it as its twin goes on a still floor; one that rides along before the first sample or after a missed one is not given the speed again |
| `tests/hosted/game.rs` | The shared 18-body test host. The floor has a height, normal, point velocity and friction coefficient. Each contact uses the velocity relative to that floor. |
| `tests/character_control.rs` | Regression checks for braking, reversing, losing the floor and releasing an off-axis hold. The optional [paired replay](../../docs/decisions/0764-test-balance-in-the-support-frame.md) measures slip, stance time, falls, joint separation and the cost of the hosted step. |
| `notice/nldelirium-NOTICE.txt` | The notice shipped beside the module: its licence, that it is a modified build, what was changed and where the source is |

## How the body is fitted and shown

A carrier is an 18-body ValveBiped skeleton; the engine's body has 21 parts (hips, two legs of three, four spine
parts, neck, head, two arms of four). `active_model.lua` says which bone is which part. Every physical bone turns
with a part. The spine's and the neck's other bones are on parts too, so that a takeover places every part where
the bones are; but the pose handed back turns only the 18 physical bones and keeps the others rigid on their
parent, as Source's ragdoll holds them, so no body is ever asked to leave its joint.

The engine moves the body with its own physics (its LEAD mode), as its guide tells hosts to: a game's own joints
lack the armature its muscles are tuned for. Its step is a sixtieth of a second of its own clock; a body that runs
at another size (legs outside 0.9 to 1.1 of a person's) has a faster or slower clock, and `Engine::step` runs whole
engine steps and hands back the pose between the last two by the time left over, whatever the game's tick is.

### The fit

The engine's fit turns its hips by the line from the middle of the hip joints to its first spine joint, and its
chest by the line from the middle of the collarbones to the lower joint of its neck; and it hangs the legs from the
hips' place. A ValveBiped carrier has those points elsewhere (its Pelvis bone 8 cm over its hip joints and ahead of
them, its first spine bones on the Pelvis, its neck bone straight over its collarbones). Fitted to the bones as
they are, the first carriers measured got hips pitched 42 degrees into their limits and legs hung 6.6 cm too high:
every takeover began with the engine pulling the hips 4 cm and the lower spine 20 degrees, and the body stood
ankle-deep in the floor. `Engine::seat` therefore puts those three joints where the engine's own body has them,
from the carrier's hip joints and collarbones at the carrier's own width; none of them is a joint the carrier's
ragdoll bends at. The spine joints no bone gives lie on the line up to the chest.

`BodyOptions::drop` fits the ankles lower or higher than the foot bones: the engine's foot is a bare one, and a
model in shoes stands at another height over its sole. `create_body` says where the fitted body's soles are
(`low`), and the Lua tries again until they are the model's (`active_model.lua`, `M.NextDrop`).

The pose a body is fitted in is the pose its muscles hold when nothing else asks. The Lua therefore hands the
skeleton over with its arms hanging (`M.StandSkeleton`), not in the model's A or T pose.

### A takeover

An agent is made where its body is, placed, runs two steps on its own (`WARM_STEPS`), is placed again and runs one
more (`AFTER_STEPS`). The engine carries what it knew of an agent's place over its next two steps: with agents made
at the world's origin, a shot in the tick of a takeover threw a character at 8 to 49 m/s, more the farther from
the origin it stood; and a push in the step right after a placing arrives at a quarter to a half of its strength.
After the warm-up a hit in the tick of the takeover pushes as the same hit a second later (the crate's test).

`Engine::renew` gives an actor a fresh agent in its world, in a pose given or in the one it has: the engine's
balance does not hold a body it has already lost, so a character helped back up gets one standing where it hangs.

The engine's joints cannot hold every pose a game hands it: its elbow is a hinge, and a game's animation turns a
forearm about its own length; a wrist or a neck may be past the engine's range; a body that lay as the game's
ragdoll lies as the game's joints let it. The engine pulls such a pose into its own in its first step (up to 14 cm
and 80 degrees at a hand, measured at an NPC's takeover), which showed as a jump. So the pose handed out begins
exactly as the pose taken (`Ease`): each physical body's turn against the engine's at the takeover, and the hips'
place against the engine's, are kept and fade out. For as long as the poses differ (the third round): 0.16 s for a
pose the fit holds, up to 0.5 s for one it cannot follow (a forearm turned a right angle about its own length), never
over 0.6 s; `Ease(id)` says how long in all and how much is left.

### A standing body's feet (the third round)

A body the engine keeps on its feet slides away under itself: a centimetre a second at first, every body tried,
every floor, every friction (backward, with the carriers measured: the user's "too backward" of 2026-12-02). While
both feet are planted and the body balances without stepping, `Engine::plant` takes that creep back out of every
part's place after each step; a body that is pushed steps as it will. Seven seconds standing: 2.6 cm before, 0.2 cm
with it. On by default; `Switches`' fifth argument turns it off or on again (its fourth is whether bodies are
stepped side by side; both are left as they are when not given).

### Walls, shots that pass, an attacker, a fall (the third round)

- `Boxes(id, flat)` gives an actor's world its boxes (16 numbers each: centre, angles, half size, velocity, spin,
  kind), at most 64; they stay when the ground is given again (`World`), which the game does every couple of
  seconds. The game lays them on the walls round a body.
- `Near(id, from, direction)` tells of a shot that passed the actor by: within 1.5 m of its head or chest it
  flinches and looks, and answers true. `Dive(id, gap)`: shot at again within `gap` seconds (and more than half a
  second after the first), it dives out of the line; 0, the engine's default, never.
- `Attacker(id, places, armed)`: the attacker's hips, spine, chest and head; the actor looks at the head, and,
  armed, points the gun in its right hand there. `GunReady(id)` is true once for each shot the engine times.
  A fresh agent (`Renew`) has forgotten its attacker, its dive, its tasks and its leashes.
- `FallDown(id, heading)` starts the engine's staged fall over an edge and says whether it began. Its heading is 0
  to 1 of a turn in the world's own axes, whichever way the actor faces: 0 is -y, a quarter +x, a half +y. (The
  crate's test asks every way of bodies turned three ways: a first trial, on a body that faced -y, had read it as
  the body's own.)
- `Thrown(id, at, velocity, look, avoid)`: a thing coming at the actor, to look at or to duck.

### What the game's physics does to a body (the second round)

In the game a character has 18 colliders, one for each body of its carrier's ragdoll, of that body's own shape
(the Hotloader's `active_body.lua`). They are ordinary bodies of the game's physics without gravity, and the game's
physics is the only thing that says what a crate does to an arm. The module keeps the two physics together without
either holding the other:

- `drive` says, for each collider, the velocity and the spin that take it from where it was seen to where the
  engine's body is at the end of the tick (the centre of mass moves on a straight line, the turn is about its own
  axes), or that it is to be put in place (never seen yet, or farther off than the caller allows). With nothing in
  the way such a collider ends the tick exactly there (measured in the game: no error in place or velocity);
- `feel` compares, a tick later, the velocity and spin each collider has with the ones it was given. The
  difference is what the game's physics did to it, and goes to the engine's body as impulses: each of the engine's
  parts that rides with that collider gets its own mass times the change of velocity at its centre, and a couple
  for the change of spin. Changes under a gate are noise and are left out; a collider that is not where it was sent
  by more than 0.6 m (removed, parked) pushes nothing;
- `masses` gives what each collider weighs: the engine's parts that ride with it, scaled to the body's weight.

### A body the game's physics moves (the fourth round)

From the fourth round ([ADR 0310](../../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md))
an actor can be *hosted* (`host`; Lua's `Host`, `Hosted`): the game's ragdoll is a simulated one, and each tick
goes `sync`, `step`, `lead` (Lua's `Sync`, `Step`, `Lead`).

- The engine runs the actor in its FOLLOW mode and steps it once a call for exactly the game's tick. FOLLOW mode
  offers a host forces and torques; they are not used: the engine's muscles are tuned for the armature its own
  integration has, and a host without it sinks or blows up (the engine's own Bullet example says so). What its
  integrated step made of the body is used as a motion instead.
- The engine keeps of a body its hips' place and motion and every part's turn and spin: it joins its parts again
  from the hips at the start of each step (`rejoin` in its `ragdoll.rs`: a limb's place and its velocity are worked
  out from its parent's and overwritten). So `sync` gives the engine, on top of what its own step left, the change
  the game's physics made of every body's spin against what `lead` asked, and gives the hips the change of the
  whole body's momentum over its weight, less what the spins' changes say of it (the game's solver closes a joint
  with opposite nudges on its two bodies: with the hips' own change taken, a standing body gained an inch a second
  each tick and walked aside). A part is turned as the game has its body where the game stopped or pushed it; a
  body that arrived, or that did what it was told and is only still on its way, keeps the engine's own numbers, so
  nothing of the way through inches, degrees and single precision gets into a body that stands, and the engine is
  not set back to an uncorrected pose every tick after a takeover. The three parts whose bones have no body in the game (the lower spine's two, the neck's) keep what the
  engine had them do against the body they ride with.
- `lead` asks the same of the game's bodies, through the game's own joints: each body the spin that turns it to
  the engine's pose in one step (what the engine did to put the pose right, an elbow onto its hinge, at no more than
  a set pace over the motion it had), the hips the velocity that takes them to their place, and every other body the
  velocity its joint has (its parent's at the joint as the game has the two bodies now, and its own turn about its
  end of it; a joint the game let come apart is drawn together a little each step). Source joins a ragdoll's body
  to its parent at the body's own bone, so a body's frame's origin is its end of the joint, and where that is in
  the parent's frame is read from the skeleton the body was made of (`body_anchor`).
- The first version exchanged every body's place and velocity instead. It passed its trials against a game whose
  bodies had no joints and failed in the game: a body that had fallen never came to rest (16 seconds at 300 to 560
  inches a second, the game's physics taking 230 to 480 N s out of it each tick). Each limb's own change of
  velocity was asked for again in the next `lead`, although the game's joints had told every body of it already,
  and each limb was sent to a place at a pace of its own. `tests/hosted.rs` has the game with joints that shows it.
- **The seat.** The engine keeps its balance by what its feet feel of its own ground, and the game's floor is not
  the engine's to the millimetre. Where the game's floor holds the feet over the engine's ground, the engine's
  ground carries nothing and the body swayed a hand's width to a pace's (the trial, 0.5 to 5 cm). What tells is the
  game taking from a foot's way down step after step: a foot on the engine's ground is not sent down. So while the
  body keeps its balance and that goes on, the engine has the body a little lower than the game has it (at most
  8 cm), and `pose` hands out the game's height. Lua's `Seated` reads it.
  After a stable stance the host can report whether either sole actually touches the floor.
  Pass false in slot 13 of `Sync` to veto a new height increase for that sample, leaving the
  vertical feedback history, gradual decay and all physical impulses unchanged. True or nil
  retains the original calculation. The history of vetoed samples ends with the veto, so a swing
  in the air does not raise the seat of the foot that lands. For a stationary support leave slots
  10 through 12 nil. The [hosted regression](tests/hosted.rs) checks the original and optional
  calls against a swinging foot clear of the floor at 15 and 20 ms, and its landing. See
  [ADR 0783](../../docs/decisions/0783-require-sole-contact-before-adding-height.md).
- On a moving platform `Sync` accepts three more numbers after the observation masks, the support velocity in inches
  per second. `support_velocity` and `transport` run the balance step in the translating frame and restore world
  positions and velocities before `Lead`. The host bounds the change by the contact friction. A final zero sample
  brakes with the support. Omitting the sample preserves momentum when contact ends. The static path needs no
  frame conversion. Only horizontal travel is requested by the host.
  Each change of the support's velocity reaches the body once. What the game's own step gave the whole body along
  that change, measured against the last `Lead`, is in its velocity already: its contact friction may have done all
  of it, some or none. `carried` therefore lets the balance step begin in the frame the body has so far, and only
  the rest is added after it. What the game gave beyond one sample, or a little against it, counts with the next.
  At the first sample, also after a missed one, all that the body moves along with the support counts.
- `Observe` starts both interpolation samples at the measured pose. It seeds the first `Lead` after a release with
  each measured spin and the hip velocity so the same joint correction limit applies across the handoff.
- When both soles have lost the floor the host refreshes the terrain. A final true argument to `World`
  after the heights calls `release_terrain` and reports how many foot contacts with the previous terrain
  were discarded. Ordinary resampling keeps its previous behaviour. The SDK helper leaves contacts with
  bodies, boxes and other parts untouched.
- A get-up's clip holds every part, so `get_up` leaves the hosted mode by itself; the game's bodies are then led
  to the clip's pose (`lead` with a pose given) and only looked at (`sync` with weight 0). Toward such a pose a
  body is not pushed on: for six steps after the game's physics last changed what was asked of the hips' velocity
  or of a body's spin, that way is cut to a light press, because the game's physics gives way a little to a body
  pushed into the map every step.

### A pull

`drag` pulls a part toward a point with a capped, damped spring applied each engine step, as the engine's own
playroom drags a character with its pointer (there 1500 N/m and 1500 N; the caller says how stiff and how strong).
The part is the one nearest a point given, and stays the same while the target moves. `undrag` ends it.

### Getting up

The engine's learned get-up (`getup.net`) brought none of 48 lying bodies of ours to its feet, and being drawn up
by the chest (the first round's way) looks like a puppet lifted. The engine's playroom has stand-in get-up motions
of its own, from the front and from the back, with hands and feet planted; `get_up` plays them on a body:

1. the agent takes the pose the body lies in as the game has it (`nm_rig_take`), is held on its motion with every
   part keyframed, and runs four steps on the lying pose so that its joints have had their say (held on a pose, the
   engine's parts still give to its joints: 8 cm at a hand);
2. the pose handed out is eased from exactly where the body was seen (the takeover's ease);
3. each step the 21 parts are given their places in the motion, blended from where each lay over the first 0.6 s;
   no joint of the carrier goes lower than its lowest joint lay (the skeleton is lifted by what one would);
4. when the motion is over the body is held in its last pose and `state` says so (slot 35: 0 none, 1 under way,
   2 over). The caller then gives the actor a fresh agent standing there (`renew`), which is what makes it stay up.

`get_up_stop` ends a get-up where it is (a hit, a pull): the body is its physics' again.

### The arms at rest (the fifth round)

The engine brings every joint its behaviours have nothing else for back to its zero pose (its body balance blends the
whole upper body there every step), and takes that pose from the pose its agent is made in: the fit's, the carrier's
bind pose. A carrier's bind pose is an A-pose, and a citizen standing on the engine's balance held its upper arms 41
degrees out from its sides with its elbows straight (the user's report of 2026-12-03: "arms always trying to keep
straight"). So every agent made upright (`spawn`, `renew`; its head over its hips by half the bind pose's height or
more) is given arms at rest (`rest_arms`): from the carrier's own bind pose, each upper arm is turned to hang
`REST_OUT` (11) degrees out and `REST_AHEAD` (9) ahead, the forearm and hand are turned with it, and the elbow is
bent `REST_ELBOW` (32) degrees forward; that pose is the agent's incoming pose for a moment, and the engine reads the
arms' joint angles from it as it reads any pose it is given, into the zero pose (`nm_agent_zero_from_incoming`; then
the incoming pose is cleared). Standing, gravity takes some of it: the arms hang 8 to 10 degrees out with the elbows
bent 15 to 18, from a T-pose rig as from an A-pose one. The engine's own arm behaviours (the swing with the gait,
the arms out to a push, a hand on a wound, a brace) set the arms as before and fall back to this pose. An agent made
lying keeps the bind pose's arms until a fresh agent stands: given the rest where it lay, the get-up's first steps
drew its arms there, twice as far as without. A failure leaves the bind pose's arms and is kept among the actor's
events. `zero_angles` reads the zero pose, and sets some of it, for trials. The engine offers neither: the build puts
both functions into its C interface (`pins.delirium.zero`).

### Bent elbows, a level head and a shot's look (the sixth round, ADR 0330)

The arms at rest were not enough: the engine's reactions aim an arm they have nothing for straight (the balance's
arms in a stagger, the arm left out of a wound grab, the arm that points a gun), and an elbow read 0 degrees for
seconds (the user's report of 2026-12-03 on the fifth round: "Fix the straight elbows in reactions too"; the trial
read the elbow's aim at 0 with the muscle at full strength, so it was the engine's aim and not gravity). Every agent
made upright is given an elbow floor with its arms' rest (`elbow_floor`, `REST_FLOOR`, 16 degrees): the build's edit
`elbow-floor` keeps each elbow's aim no straighter than that after the behaviours and the holds have set it, so a
hanging arm reads 12 to 19 degrees and a pointing one 16, and a hit can still swing an arm past it. Lua's `ElbowFloor`
changes it. In a hosted body (`sync`) an arm's bodies (`ARMS`) keep the engine's own turn and spin through differences
with the game's under `ARM_SAME_TURN` (6 degrees) and `ARM_TOLD_W` (a push's size), where every other body takes the
game's for anything over `TOLD_W`: taking the game's undid the engine's muscles on an arm each step. In the PoC that took
the left elbow of a hosted body from 0 to 3 degrees to 1 to 18; past that the game's body does not take the engine's
bend yet (open; the sixth round's report).

The engine's head looks, and several reactions, take a neck at 0 for a level head, where a carrier's bind pose holds
the head level over a neck bent forward (a citizen's zero pose had the neck at -0.34 rad): a reaction that looked at
anything, or set the neck straight, held the head 19 to 30 degrees low, and a shot's look at the shooter came out as a
look at the floor before them. Every agent, lying or not, has its neck and head joints recentred at the carrier's bind
pose (`level_head`): the engine's own recentring (its playroom's `recentre_joints`), with the parts turned as the bind
pose has them for that call (`nm_agent_recentre_from_incoming`), and those joints' zero is then 0. And a shot through
the C interface never knew who fired it: the edit `shot-look` gives a shot's reaction the attacker the agent was given
(`set_attacker`, Lua's `Attacker`, unarmed for a look alone), so it looks at the wound and at the attacker by turns,
as the engine's own shot task does. The module's trial on a citizen, a shot in the chest with the shooter 5 m ahead:
the face within 30 degrees of the shooter in 18 of 24 looks (2 before), more than 30 degrees down in 3 (19 before).
The test `the_elbows_stay_bent_and_the_head_looks_up` checks both, with the rest and without it.

### Several bodies

Each actor has a world of its own, so the engine's bodies do not meet (in the game they meet through their
colliders), and a step can run them side by side: with two or more
due, `Engine::step` hands each to a thread of a small pool of the engine's own `rayon` (half the computer's
threads, at most six; none on a computer with fewer than four). The module pins itself before opening the solver. Its internal task pool can start for one actor and its parked workers outlive the Lua state. Measured with four bodies in the game: 0.78 ms a tick for the steps side by side, 2.3 ms one after another.

## Build and test

```powershell
tools\ci\build_delirium.ps1 -Test                                   # fetches the engine at its pin; needs Rust
tools\ci\build_delirium.ps1 -Source <a clone at the pin> -RustRoot <folder with rustup\ and cargo\> -Test
```

[`tools/ci/build_delirium.ps1`](../../tools/ci/build_delirium.ps1.md) lays the crate out beside the engine's source,
makes the three changes to the engine (its C interface gets two functions that read and set an agent's zero pose;
its C entry points unwind instead of aborting, so a fault ends one body and not the game; its extra behaviours'
follow-up lines are sent on at the next step, as its playroom does), cuts the
playroom's get-up motions out of its `getup.rs` into `upstream/getup_own.rs`, builds with the
pinned toolchain and the C runtime linked in, runs the tests, and checks the module exports `gmod13_open` and
`gmod13_close`, needs no redistributable and holds no folder of the machine that built it.

## Licence

This folder's source is MIT, like the repository. Delirium Physics is GPL-3.0-only, so the **built module is
conveyed under GPL-3.0-only** (see [../README.md](../README.md)).
