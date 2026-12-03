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

## The user's report on the round, and the fix

The user's report of 2026-12-02 on this round: "The round's result needs adjustment, currently it is very buggy.
1. Where is the delirium-physics part? I don't see the character does anything in game when hit, just a minor body
lean and return within a second. [...] 2. The physics grabbing is strange, by point the physics gun to the character
and not moving it, the character can't stand and instantly dropped to the ground, off from the behavior of round 3.
It is making the leans, steps and resists behavior completely gone." Both were things this round added, and both had
passed its tests. [ADR 0321](../decisions/0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md)
has the decisions; this is what was found and what the runs showed.

### The hit

The lean is the round's flinch: a hit under 12 % of a character's full health left it on its animation and turned
its spine for 0.62 s. A pistol takes 5, an SMG 4; a soldier has 50 health. The round's own test shot a citizen of 40
health with 6. The flinch is now off by default.

That alone would not have reached the user's game. The game keeps every archived console variable's value in
`cfg/server.vdf`, changed or not: the PoC's own file still had `"mmdhl_active_ragdoll_flinch" "12"` from this round's
runs, and the first run of the fix showed it (the probe printed 12, and a soldier hit in the leg by an SMG leant and
ran on). So a setting that still holds an old default is moved once per server (`mmdhl_active_ragdoll_defaults`), as
the collision joints did in ADR 0298. In the next run the same file came up as 0, and:

| Hit, with the settings as they come | Before | After |
|---|---|---|
| Pistol (5) in a citizen's chest (40 health) | taken (5 is over 4.8) | taken: it staggers 25 to 31 units, a hand at the wound, and is back on its animation 4.5 s on |
| SMG (4) in a soldier's leg (50 health) | a lean, and it ran on | taken: it staggers, its leg gives way at 2.5 s, it lies 2 s and gets up |
| SMG (4) in a soldier's chest | a lean | taken: it steps back 20 to 40 units and is back 5 s on |

### The physics gun

The round's hold told every body the gun took to hang (`D.Held`: the engine's behaviours are stopped, the balance
with them). A character on its feet now keeps its balance in the gun's hold, and is carried only once it is off its
feet. Four versions of that were built and run:

1. **The engine's spring, its far end led to the beam's end at a walk.** In the PoC a character held still stood (its
   hips within 2 units for 6 s), stepped 68 units after a beam drawn aside, and never fell. The user, reading that:
   "the character should more closely be grabbed by physics gun, which means that if the physics gun get moved too
   fast, the character can not keep up and could lost balance. The character's physics gun active location should
   be more attached to the physics gun."
2. **The game's hold on the point, the engine balancing.** The point aimed at is held on the beam's end by the
   game's physics, as a carried body's is, and nothing of the engine's is stopped. Against the made-up game with
   joints: it stands while the beam is still, keeps its feet with the point within 20 cm of the beam's end while
   the beam goes at up to 2.5 m/s, and loses them at 3 m/s and more. At the hold's own pace (1200 inches a second)
   a flick of 2.5 m threw it, its chest at 16 m/s and its hips 0.9 m off the ground, so a character on its feet is
   drawn at 200 at the most. In the PoC it stood, stepped 102 units after a beam drawn at 20 degrees a second with
   the point 4 to 7 units from the beam's end, and lost its feet when the beam went at 60. Then two things went
   wrong. The beam's end keeps its height and the ground does not: drawn over ground 5 units lower the character
   hung with its feet off the ground and never found them, and one drawn up a slope hung by its head with its knees
   on the ground. And a citizen that was crouching to pick a weapon up when the gun took it, by a point on its hips,
   stood up, turned about that point and was upside down within a second: the hips are the engine's root.
3. **The same, at the height its standing pose gives the point, and not by the hips.** Up and down a character on
   its feet was held at the height its standing pose gives the point over the ground it is on, plus what the beam's
   end has been raised or lowered since the gun took it, less a band; a character taken by its hips is held by the
   body over them. With the development build it did all of the table below; with the package as built the
   character stood with its feet 3 units off the ground (the pose is the model's: the body stands where the
   engine's balance and the game's floor put it, and the lift the engine's ground gets under a living character was
   on top), and as it walked after the beam its hips crossed the height at which it counts as lifted and it was
   carried for two seconds.
4. **Along the ground only, the body held a fifth of the character, never the hips.** The hold sets the point's
   velocity along the ground, and up and down the point keeps the engine's word: the character stands and steps at
   its own height. Only a beam's end raised or lowered beyond the band takes the point up or down, by what is over
   it, from where it was. In the run of the package as built of the version before, a character carried by its hand
   lay on the ground with the hand 16 to 32 units under the beam: the game's joints drew the light hand back to the
   body. The body held now weighs a fifth of the character while the gun has it; a body carried by its hips swung
   with twenty times the energy of one carried by its chest in the module's trials, so the body over the hips is
   held instead, standing or carried. And a character set on its feet by the gun stood at up to 1.17 of the bind
   pose's height (the lift of a living character's ground and the engine's stance) and was taken for lifted at
   1.12, again and again, so lifted is now over 1.3. That is what is in the package.

What the PoC run of the third version showed with the development build (gm_construct, a citizen taken by its chest
at 200 units), the fourth's in [the run of the package as built](#the-run-of-the-package-as-built-after-the-fix):

| What the gun does | What the character does |
|---|---|
| Held still, 3 s | stands: its hips within 1 unit, the point on the beam's end |
| The beam drawn aside at 20 degrees a second (70 units a second), 105 units | walks after it, the point 2 to 5 units from the beam's end, and stands there |
| The beam drawn back at 60 degrees a second (209 units a second) | leans to 0.76 of upright, loses its feet half a second on and is carried; the point catches the beam up; 3 s after the gun stopped it is on its feet again |
| The beam raised 80 units in a second | carried, its hips 124 units over the ground |
| Lowered again | hangs, its legs swinging, and stands 2.4 s after it came down |
| Let go | stands, and its picture goes back to its animation |
| A flick of 35 degrees with the gun on its upper arm | drawn 117 units by the arm in a second and a half, on its feet throughout |
| The gun's other button, on its upper arm | the arm is frozen where it is and the character stands by it; the trigger held on does not take it again |

The tie had lasted one tick in the first run of the fix: the game asks the gun's hook again at every tick the
trigger is held over a thing the gun does not hold, and that took the body again and untied it.

Two of these runs had something else in them: a character taken by the gun with no command of the probe's, and a
view that was not where the probe had put it. The gun's own lines say what it was ("held by its L_UpperArm"): mouse
clicks and movement reaching the game's window while someone used the computer. The run of the package as built
shuts the mouse and the bound keys out of the game (`InputMouseApply`, `PlayerBindPress`).

**Where it stands:** on `main` as `61902d25`, published to the project's item as `0.0.0-dev.20261203075716+a78d9bc9` (the change note is the
version line with the commit's neutral subject); still off by default, inert while off, and not on the Workshop
page, in the changelog or in the README.

### The run of the package as built, after the fix

The package built from the commit's tree, in the PoC (gm_construct), the mouse and the keys kept out of the game:

| What | What it did |
|---|---|
| The settings as they come | the flinch read 0 at the start: the PoC's `server.vdf` had kept 12, and it was moved |
| A pistol's bullet in a citizen's chest | the engine's: it staggered 16 to 27 units with a hand at the wound and was back on its animation 5 s on |
| An SMG's bullet in a soldier's leg | its leg gave way 2.5 s on; it lay, got up 8 s on and stood |
| The gun on a citizen's chest, held still, 3 s | it stood at its own height (hips 39.6 to 40.2 units over the ground, feet on it), the point on the beam's end |
| The beam drawn aside at 20 degrees a second | it walked 86 units after the point and stood |
| The beam drawn back at 60 degrees a second | it could not keep up: its trunk went to 0.69 of upright and it lost its feet; carried, it hung by its chest and was on its feet again 1.5 s on |
| The beam raised, then lowered | carried, its hips 97 units over the ground; set down, on its feet at once |
| Let go | it stood, and its picture went back to its animation |
| The gun on a citizen's right hand, held still | it stood, the hand 5 units from the beam's end |
| Drawn aside by the hand at 20 degrees a second | it leant after its arm, stumbled and went down; carried by the hand, the hand 1 to 4 units from the beam's end |
| Lifted by the hand | it hung from its raised hand, its feet 50 to 75 units off the ground |
| One knocked down, taken where it lay and lifted to standing height | carried by its chest, then on its feet within 1.5 s; let go, it stood and went back |
| The gun's other button on a forearm | the forearm frozen in the air, the character standing by it with the trigger held and let go; a reload let it go |
| The switch off | no hooks, no bodies, the engine closed |

No Lua errors.

### Tests

- The module: three more tests against the made-up game (`delirium/native/tests/hosted.rs`): a body the gun holds
  keeps its feet until the beam outruns it (still; drawn 2.5 m at 1.5 m/s to its side, forward and backward; at 6
  m/s and at once it loses them, drawn and not thrown), a body the beam lifts is off the ground though the engine
  says it balances, and a carried body set down stands with a fresh agent from 5 to 70 cm up (with the agent it had
  it stood in about half the trials, which is why it gets a fresh one).
- The Lua harness: the scenario `lasting`'s part on the gun, written again, and a new scenario `defaults`. 44 single
  changes to the code (the gun always carrying or never, the pace, the catch-up, up and down held always or never,
  the band, the hips, the tie, a limp body, the defaults' move, and so on) each fail a scenario.
