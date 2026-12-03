# The Dynamic Active Ragdoll, round four: report (2026-12-02)

[ADR 0310](../decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md), after
[ADR 0307](../decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md) and its
[report](active-ragdoll-round3-report.md). The user's message of 2026-12-02 on the third round: "Your proposals for
a next round are accepted. Additionally, Let's work on a round 4 improvement. [...] A driven source ragdoll is
preferred if we currently don't have it. And the goal is to deliver a smooth, highly interactive Delirium active
ragdoll to enhance the realism", with four points: characters that are down, getting up or active "can still easily
get clipped into other objects, wall and ground"; dragging with the physics gun "doesn't feel like a source engine
ragdoll and the ragdoll is too active and unstable, or might even feel too light"; in water the character "just
sinks and lay at the bottom"; and, "an important enhancement", more time in the active state as the engine's
playroom has it ("holding wound for longer"), characters that need not go back to their animation ("injured on
ground but not in fully source ragdoll state yet"), limbs that are disabled.

**Where it stands:** built, tested outside the game and in the PoC install (five runs with the development build
of the loop as it is now, one with the package as built), off by default, inert while off. Nothing is said of it on
the Workshop page, in the changelog or in the README, by the user's instruction of 2026-12-02. On `main` as
`1a446f85`, published to the project's item as `0.0.0-dev.20261203020626+58b1146c` (the change note is the version line
with the commit's neutral subject).

## What the four points became

| The user's point | What was built |
|---|---|
| Clipping into objects, walls and the ground | The stand-in ragdoll is simulated by the game (`mmdhl_active_ragdoll_drive`, on by default). The engine is told what the game's physics did and tells the game's bodies what to do next, as velocities and spins through the game's own joints. A get-up's clip and the blend back are poses the bodies are led to the same way, and a get-up that something blocks is stopped and tried again |
| The physics gun | The gun holds one of the game's 18 bodies by its velocity; the game's joints carry the rest, and the engine hangs as one that is carried. The other button freezes that body, reload frees it |
| Water | In water too deep to stand in a character floats, pedals, works its arms and is pushed toward the nearest ground it can stand on; a living character that walks in is handed to the engine for it (`mmdhl_active_ragdoll_swim`) |
| Lasting states | A character lingers in the engine's hands with its hand on the wound (`mmdhl_active_ragdoll_linger`); a hit arm or leg stays weak for its life (`mmdhl_active_ragdoll_limbs`); a body that went down hurt is busy on the ground, and a badly hurt one stays down, rests and stirs (`mmdhl_active_ragdoll_wounded`) |

And of the six proposals: a flinch that keeps the animation (`mmdhl_active_ragdoll_flinch`), shapes ahead of a
running character's bones, the roll down stairs, and a brace before a vehicle are built. The engine's head fitted to
the model's is not needed any more (what meets the map is the model's own head hull). The grab when falling is not
built: see the limits.

## The driven body, and the version of it that failed

The engine has two ways to run a body. The three rounds before used the one in which it integrates the body itself
(LEAD) and the game's ragdoll is placed where it has it. This round uses the other (FOLLOW): the host's physics has
the body, tells the engine every part's state before each step, and is offered the engine's muscle forces. Those are
not used, because the engine's own notes say a host without its armature sinks or blows up; the engine still
integrates its own copy in that mode, and what its step makes of the body is used as a motion.

**The first version** exchanged every body's place and velocity. `sync` kept the engine's state where the game had
done what was asked and added each body's change of velocity; `lead` sent each body toward its place in the engine's
pose: the motion the body had, whole, and the rest at no more than a set pace. Against a made-up game of 18 free
bodies it passed every offline trial (standing, a shot, a floor of the game's own, a wall, a hand). In the PoC:

| Run | What it showed |
|---|---|
| r4a | The loop works and costs 0.94 ms a tick standing; but every takeover fell within two seconds, and a hand's swing counted as a fall |
| r4b | With the bodies no longer meeting each other and a body the game holds back only pressed: a takeover stands and is handed back. A body pushed over lies almost still a second later (18 to 27 inches a second) and then speeds up again: the game's physics takes 78, 132, 190, 233 N s a tick out of it, and it never rests |
| r4c | Seven pushes each of a placed body, a driven one and a driven one without the game's joints: placed and driven both stand 100 N s and fall at 150; without the game's joints it is worse. Fallen driven bodies travel 190 to 705 units |
| r4d | A body pushed 200 N s is thrown about for 16 seconds at 300 to 560 inches a second, its hips up to 220 units over the floor, the game taking 230 to 480 N s out of it each tick. The states that last work through all of it: a character lingers 4.4 s and is handed back, a leg is hurt 0.16 then 0.31, a body is busy on the ground 1.9 s and gets up |

What was wrong was found in the engine's source and then shown outside the game:

- The engine moves each part by the velocity it had, and then *joins the parts again from the hips*
  (`crates/delirium/src/ragdoll.rs`, `rejoin`, called from the step's start; `rigid.rs`, `join`): a child's place and
  its velocity are worked out from its parent's and from its own turn and spin, and what it was given is
  overwritten. A hinge's child is turned onto the hinge and its spin against its parent kept only about the hinge.
  So the engine keeps of a body the hips' place and motion and every part's turn and spin, and nothing else.
- The first `sync` nevertheless added each limb's own change of velocity to the state it kept for `lead`, and `lead`
  passed it on as "the motion the body had". The game's joints had already told every body of that change (the
  hips pushed back, the arm's bodies turning less), so it was said twice: a body lying on the game's floor was told
  to rise by as much as the floor had just stopped it, every tick. For a body of 60 kg of limbs that is close to its
  weight; with a limb also sent to a place at up to 30 inches a second against its joint, several times that.
- A made-up game *with joints* shows it without the game (the module's `tests/hosted.rs`: 18 bodies on ball joints
  at the child bones' origins, a floor with friction, a few solver passes): with the first version a lying body's
  energy crept from 0.1 to 19 J in twelve seconds, a standing body wandered two metres with the game's floor 3 cm
  over the engine's, and a body lifted by its chest reached 17,000 J with its joints 0.9 m apart.

**The second version** exchanges what the engine keeps, through the game's own joints (the ADR has the rule; the
module's `bridge.rs` the reasons). Against the same jointed game:

| Trial | First version | Second version |
|---|---|---|
| Pushed 200 N s, twelve seconds on | 19 J and rising, limbs at 3.6 m/s | 0.3 J, lying where it lay |
| Pushed 420 N s | twitching at 1 to 2.5 m/s for eight seconds | at rest from the fifth second (0.0 J) |
| Lifted by the chest 60 cm, then let go | 17,582 J, joints 0.9 m apart, then 90 m away | 1.5 J, joints 1.9 cm apart; comes down and rests |
| A wall only the game knows, pushed 150 N s | wanders 1.8 m back from it | stays before it, standing |
| The game's floor 3 cm over the engine's | wanders at 2 m/s | stands still (seated 3.8 cm lower) |
| A fall, the get-up's clip, a fresh agent | not tried | led there in one piece, stands and keeps its balance |

**The seat** came out of the same trial. With the game's floor even half a centimetre over the engine's ground a
standing body swayed a hand's width; the engine counts a foot within reach of its ground as touching, so its own
flags did not tell. What tells is the game taking from a foot's way down, step after step (0.25 to 0.67 m/s, evened
out, against a ten-millionth when the engine's own ground carries the body). The module then has the engine's copy
a little lower: 1.3 cm for a floor 0.5 cm over, 3.8 for 3, and the body stands as still as on the engine's own
ground.

**Putting a pose right at a pace.** At a takeover the engine pulls an elbow onto its hinge and a joint into its
range (up to 80 degrees at a hand, measured in the second round), which the rounds before hid behind an ease. The
driven body follows what the engine does to a pose besides moving it at no more than 360 degrees a second, and the
hips at 30 inches a second.

## What the game runs found

Four runs with the second version in the PoC install (gm_construct, 1920 by 1080, the development build; another
session's hold had the PoC lock with no game running, and the user asked for the runs: they were made without
taking the lock). No Lua error in any; the switch off left no hook, no actor and the engine closed each time.

| Run | What it showed | What was done |
|---|---|---|
| r4e | A body pushed 200 N s fell, moved at 7 units a second a second later and at 1 after four; the game changed at most 52 N s in a tick during the fall and about 1 at rest; no joint more than 0.7 units apart. It was busy on the ground 1.8 s, got up by the clip in 3.3 s and was handed back. Beside a frozen plate it fell against the plate, lay 3 to 4 units before it and got up there with every part before the plate at every half second. Held by the chest with the physics gun it hung, was carried 44 units up, came to rest when held still and fell, lay and got up when let go; a living soldier taken by the gun's beam at its hand was pulled down by it and tied there. A character shot for 6 lingered 4.4 s and was handed back; one shot down to 6 of 40 was busy on the ground 10.7 s, rested 8.5 s as the game's ragdoll and stirred again | Nothing in the loop. But a body taken with no push still stepped aside: its hips 5.6 units in 0.4 s |
| r4f | With a body that did what it was told keeping the engine's pose: the step aside was worse, 14 units in two steps. The hips gained an inch a second each tick from the first: the game's solver closed a joint a fraction of a unit apart with a nudge on the hips and the opposite on a limb, and only the hips' was taken. The flinch (three submachine-gun hits, the character still on its animation at 41 of 50), the brace before a jeep and a living soldier taken 0.35 s before the jeep were as designed. In a lake 600 units deep a character that had sunk 500 units before it was taken floated up to 250 under the surface and stayed: the surface had been looked for 300 units over it, which was under water too. A body that slid off a kerb rolled, and went on rolling over level ground | The hips get the change of the whole body's momentum, not their own; the surface is looked for upward until it is found; the roll needs the ground to go on down and ends on level ground |
| r4g | A body taken with no push kept its hips within a unit for 0.3 s, moved 4 units in 0.6 s and took one step; before the jeep's hit it stood within 0.1 unit for half a second. In the shallows of the lake a body was told to swim and to stand in turns, eight times in ten seconds, rode with its hips 16 units out of the water, and its get-up was counted as blocked | A swimmer stays one until the water is knee-deep and gets up at once where it lands; the engine's float is under the body's weight (the game's water lifts the game's bodies too) and a push keeps it up; a get-up in water is given more room |
| r4h | A body shot and pushed 300 N s was at rest a second later (8, 4, 2 units a second), busy 2.3 s, up by the clip in 3 s and stood still. A swimmer stayed within 10 units of the surface for 13 s, moved 430 units toward the shallows at 35 to 45 units a second and landed there once. A body taken with no push took one step to the side in the first 0.4 s (its feet 3.7 units apart as the animation stands, 12.8 after) and stood | The float's shares only (more at the chest, less elsewhere, so that the head is the part that is up) |

**The package as built** (run r4p: the package built from this tree, the module deployed by the loader, no
development add-on): the module answered 0.4.0; a body taken with no push kept its hips within 2.4 units and did not
step; one shot and pushed 300 N s was at rest two seconds later, busy 2.1 s, up in 3.3 s and stood; a swimmer made
for the shallows of a gently sloping shore, landed, slid back into the deep and swam in again three times in
eighteen seconds. That last was answered after the run (a body that lands lying in the shallows is pushed on up the
shore for four seconds) and tried with the development build (run r4i, no error; there, in the lake's deep end with
walls for sides, a swimmer found no place to stand within reach and stayed afloat at the surface, treading water,
for the 26 s it was watched). The package of the commit differs from the one that was run by that change and by
the float's shares, both in `active_world.lua`.

What is left of the step at a takeover is the engine's own: a citizen's animation stands with its feet a hand's
width apart, one ahead of the other, and the engine widens that to its own stance with one step, then stands. The
third round's placed body did not show it within the 0.8 s it was watched.

On the lake's bank, a slope of about one in fourteen, a standing driven body stepped downhill at 50 to 70 units a
second for nine seconds before it reached the water. Slopes were not tried in the rounds before; this one was found
by accident and is not looked into yet.

## The package as built

- The Model Hotloader's Lua: `active_drive.lua` is new; `active.lua`, `active_model.lua`, `active_body.lua`,
  `active_world.lua` and `active_ui.lua` changed; seven catalogs have twelve more lines each. 34 settings and the
  switch.
- The module `gmsv_nldelirium_win64.dll` 0.4.0: 64 functions (`Host`, `Hosted`, `Sync`, `Lead`, `Seated` new).
  Built with a second change to the engine's source: its step sends the follow-up lines of the engine's extra
  behaviours on at the next step, as its playroom does (`pins.delirium.relay`); without it the injured-on-the-ground
  behaviour stopped after its first step. The shipped notice says so.
- The companion's list of bundled Lua has the new file.

## Tests

- `delirium/native/tests/hosted.rs`, new, five tests against the jointed game: stands and keeps its balance when
  shot; falls and comes to rest (200 and 420 N s); seated on a floor the game has higher (1 and 3 cm) and not on one
  it has lower; keeps to a wall and to a hand that lifts it; falls, gets up by the clip and stands under the game's
  physics again. The crate's other tests are unchanged (`body.rs`, `math`).
- `tools/tests/hotloader_active_harness.lua`: three new scenarios, `driven`, `lasting` and `proposals`; the 30 of
  the rounds before run with the body placed and with no lingering, hurt limbs or flinch, as they were written.
  `tools/tests/test_hotloader_active.py` runs them and checks the pieces (64 functions, the Lua asks for `Host`,
  `Sync`, `Lead` before it switches on, 35 console variables, eight Lua files in the render guard's list).

## What was not tested

- The package as built was run once, before the last change to `active_world.lua`; the other runs used the
  development build.
- A shore a swimmer can walk out on, to the end: the runs ended with the body landing in the shallows.
- A standing driven body on a slope, beyond the one seen by accident.
- Multiplayer (as before: a listen server's host only).
- Vehicles other than the jeep, and add-on vehicles that are not `IsVehicle`.
- Stairs in a map: the rule is tested in the harness only.
- Another add-on that moves a ragdoll's bodies while the engine drives it.

## Known limits, and choices for a next round

- **A grab when falling** is not built. The engine's grab pins a hand in the engine's own world; a body the game's
  physics moves needs the hold in the game, as the physics gun's is (the hold exists: `st.drag` in `D.After`), and
  the edge has to be found in the game's geometry: a cell of the sampled ground at the hand's height with a drop
  beside it, then the face by a trace. Proposed for the next round, with the engine told to reach for the edge.
- The engine's spine has two joints, and its neck one, that the game's ragdoll holds rigid. The engine keeps what
  it does at them for itself; the game's bodies get the turns of the bones they have. The engine's copy of the upper
  body can therefore be a few units from the game's when its spine is bent, which matters only for what the engine's
  own world stops.
- The engine's own world is still sampled (ground, walls): its balance and its falls need a ground to feel. A prop
  the engine does not know is the game's to stop, a tick later than a wall the engine knows.
- A swimming character is pushed toward the shallows; it does not swim strokes. The engine has no swimming. Its
  head is out of the water about half the time. Where no place to stand is within 1400 units it treads water for
  good.
- A flinch turns bones on the server; in a multiplayer game that is a few bone updates a tick for 0.6 s a flinch.
