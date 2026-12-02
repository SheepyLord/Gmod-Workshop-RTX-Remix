# The Dynamic Active Ragdoll, round three: report (2026-12-02)

[ADR 0307](../decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md), after
[ADR 0305](../decisions/0305-active-ragdolls-body-shapes-and-get-up.md) and its
[report](active-ragdoll-round2-report.md). The user's report of 2026-12-02 on the second round: "Nice work, let's
continue improving the experience, also propose your own improvements", with five points: the body and the
character are not in one place ("Delirium being too backward of the character, and the source ragdoll and NPC's
reaction target are all a bit backward"), and the body should be "more accurate and avoid clipping"; "more variation
of reactions on different / untested situations"; "a dynamic return to animation time", for the other transitions
too; better handling of an NPC's weapon, by its size, with finger motion ("The NPC should also show finger motion
other than just flat hand"); and "collision to objects like glass plates".

**Where it stands:** built, tested outside the game and in the PoC install (five runs with the development build,
three with the package as built), off by default, inert while off. Nothing is said of it on the Workshop page, in the
changelog or in the README, as the user's instruction of 2026-12-02 asks. On `main` as `dbb35494`; on the Workshop
item as `0.0.0-dev.20261202213928+1fa591fa`, the same content (digest `1189c365`) as the package of PoC run r3h. Its change note is the version line alone.

**How to switch it on:** as before: spawn menu, Model Hotloader library, Physics & Performance, the third sub-tab
(Dynamic Active Ragdoll), "Use active ragdolls (experimental)"; or the console, `mmdhl_active_ragdoll 1`. Single
player, or the host of a listen server. **Start the game once more after the update** before switching it on (the
engine's module is a new one, 0.3.0; a game that still has an earlier one loaded says so on the page). For
characters spawned while the switch is on.

## What the five points became

| The user's point | What was found | What was done |
|---|---|---|
| 1. The body is behind the character | Four things: the body dropped 2.7 units at every takeover and the NPC popped up at every hand-back (a carrier's animation stands about 2 units over the ground, the engine on it); the engine stands with its hips 1.4 units ahead of its ankles and a citizen's animation with them 4 ahead, so the trunk went 3 units back in the first half second; the NPC was put back by its hips, 3.1 units behind its own feet, every time; and a standing body's feet crept backward 0.37 units a second | The engine's ground is raised under a living character by the gap under its soles; the engine is told to lean as the animation leans; the NPC is put back by its feet, where its own box rests; the module keeps a standing body's feet planted. Measured after: the ankles within 0.3 units of their height through a takeover from a flat stand, the hips within 1 unit forward and back (0.3 in the last run), the NPC within an inch of where it stood after a takeover with no push, and its picture within 0.4 units of the NPC's own pose, bone by bone, when the two change places |
| 1.1 More accurate, no clipping | A wall was a spike in the ground's heights, a cell wide: a body leant into walls and went through anything thin; and with the game's brush-only trace mask a frozen prop or a pane was neither wall nor ground at all | Walls are boxes of the engine's world, laid on what 48 sweeps round the body meet, 2 units proud of the surface; the traces take everything that stands still. A body pushed at a frozen plate with 150 N s stopped with its nearest part 4 to 7 units before the plate's middle |
| 2. More variety | Every hit of a kind got the same answer; the engine's sets by weapon, its weak characters, its near miss, dive, staged fall, long fall, water and thing thrown were never asked for | All of them, behind one setting (on by default), and a second for shots that pass close |
| 3. Dynamic transition times | 0.35 s back, a quarter second after a get-up, 0.7 s steady, 2 s lying, whatever the poses and the hit | Each follows what it bridges: the poses' distance, the hit's strength, the health left |
| 4. Weapons and fingers | The weapon was hidden with the NPC; a carrier's animations leave the fingers flat | The weapon rides the body's hand, falls by its size and what happens, is fetched afterwards; a body looks at who hit it and points a kept gun there; fingers move on living NPCs and on bodies |
| 5. Glass | The engine did not know of a pane; each shape met it as a prop of that part's mass | A pane is a wall to the engine until the body meets it hard, and then takes a crushing hit of the body's weight behind the part and its speed |

## What the PoC runs found, and what was done

Eight runs on `gm_construct`, five with the development build (the branch's Lua as a temporary add-on over the
published package, the module under another name) and three with the package as built, each a probe that spawns the
bundled character as citizens and Combine soldiers, takes them over, hurts them and prints where their bodies are in
the frame they stood in.

- **Run r3b** found four things. *No tile on a frozen plate 40 units behind a body, none on a pane:* the game's own
  rule for traces drops every entity that is no brush when the mask has no monsters in it, before a filter function
  is asked: the brush-only mask the second round used had never seen a frozen prop (its "a frozen plate is ground"
  was not true). The traces now take everything solid and the filter leaves out what moves. *The body stood in the
  air:* the gap under the soles was read from the ankle, and a foot pitched in its animation read up to 1.3 units
  too high; it is now the lowest point of the feet's hulls as they are in the pose. *A pistol fell at the first hit
  in the chest:* "the arm's joint is the nearest of all" is true of every chest hit on a character that holds a
  pistol before its chest; a hit is in the arm when it lands within 4 units of the arm's line. *An NPC kicked the
  pistol it went to fetch:* its own foot's shape sent the weapon off at 785 units a second; the shapes pass weapons.
- **Run r3c** found the rest of "too backward": with the soles right, the hips still went from 0.4 behind the
  NPC's origin to 3.4 behind in 0.75 s, the feet staying; and after the hand-back the NPC's origin was 3.1 units
  behind where it had been. The engine's stance has the hips 1.4 units ahead of the ankles, the animation 4. Tried
  with the module: the engine's own lean message at 0.05 moves the hips 5.5 cm forward and holds, at 0.1 about 10.5
  cm, from 0.15 on the body walks; a shot's reaction drops the lean, and with it told again every half second the
  hips are back within two seconds at no cost to the balance. So the engine leans by the difference, and the NPC is
  put back by its feet.
- **Run r3d**, after both: through a takeover with no push the pelvis stayed within 1 unit forward and back (0.3
  in the last run), the planted foot within 0.1 unit of its height. A citizen's pistol stayed on the body's hand through a hit in the leg
  and was the NPC's again after the hand-back; a soldier pushed with 150 N s at a frozen plate 45 units behind it
  stopped with its nearest part 4 units before the plate's middle and stepped back; a citizen pushed with 300 N s
  at a pane of the glass add-on met it at 404 units a second with 14 kg behind the part: 94 points of crushing
  damage, the pane cracked and shed pieces, and the body went down at its foot; a shock dropped a submachine gun
  and lasted by its damage; a crate thrown at 418 units a second was looked at before it hit.
- **Run r3p, the package as built**, found what the development runs had not been asked: where the picture goes on
  its way back. Looked at every quarter second, the picture drifted 3.5 units aside and 2 up while it "went back",
  and jumped to the NPC at the hand-back. **The game's server keeps an animating entity's bones for a tenth of a
  second and does not make them again when the entity is moved**: the pose read right after the NPC was seated was
  the pose of where it had waited (under the body's hips, 2 units up). The round before had the same fault, smaller:
  its NPC was seated under the hips, so only the height was off.
- **Run r3e** read the pose once, where the NPC waits, in the NPC's own frame, and placed it where the NPC is then
  seated. The picture arrived on the NPC to a tenth of a unit, bone by bone, but for one foot: **the server sets an
  NPC's feet on what is under them** (the model's foot IK, traces that pass NPCs and what the NPC owns), and the
  waiting NPC had its left foot 16 units up, on the body that stands in for it; the picture lifted a leg on its way
  back. The same run measured the traces by themselves (see the cost below): a list of the body's own things for
  each trace to pass, added after r3d on a wrong reading of its profile, was no faster than the filter, and went
  out again.
- **Run r3f** made the body its NPC's own to the game's traces (its owner, as its shapes have it), and, to be sure
  of the feet, seated the NPC first and read its pose there an eighth of a second later. In both takeovers every
  bone looked at was on the NPC's own to a tenth. The server's bones, measured on a standing citizen read every
  tick: made again every seventh tick (0.105 s); lifted 50 units, its bones followed six ticks later.
- **Run r3g, the package as built with that**, had one takeover of two in which the right foot of the pose was 3
  units from where the NPC then showed it. **The server holds a foot the animation has planted to its place in the
  world, and lets go of it slowly after a move**: an eighth of a second after the seating 2.9 of 3.3 units were
  left, 0.7 s after it none. So the pose is read as in r3e, where the NPC has waited undisturbed (it follows its
  body by steps, and one moved less than 0.6 s ago is held still until then), with the body its own to traces.
  Everything else of that run was as in the table below, which is the next run's.

## The package as built

Run r3h: the package built in the worktree (`tools/build_package.py`, 2325 files), the loader deploying the
module from it (the module says version 0.3.0), no development override.

| Case | Result |
|---|---|
| The map's start, the switch off | 0 hooks, the module installed and not loaded |
| A citizen with a submachine gun, taken with no push, twice | The ground under it raised 2.7 units; through 0.8 s in the engine's hands its pelvis within 0.3 units forward and back of where the animation had it, its ankles within 0.2 units of their height, its gun on the body's hand, the hand's state a grip; its picture back to its animation in 0.88 s and, at its last look before the hand-back, within 0.4 units of the NPC's own pose at every bone looked at (0.2 the second time); the NPC 0.6 units from where it had stood |
| A citizen with a pistol, shot in the leg (3 damage), then two shots that pass 21 units by | A weak character: the weak set for the hit, the pistol kept (one hit of three), a free hand spread; each passing shot felt, and at the second the character, one that dives, went down, the pistol falling as it did; up from its back in 3.0 s after lying 2.7 s, its picture back in 0.24 s (the poses 3 units apart), handed back with 37 of 40 |
| A Combine soldier with a rifle, pushed with 150 N s at a frozen plate 45 units behind it | 15 wall tiles before its first step, 21 as it moved; stopped with its nearest part 7 units before the plate's middle, stepped back, its picture back in 0.88 s, handed back with its rifle (no hit: a big weapon falls at the first) |
| A citizen pushed with 300 N s at a pane of the glass add-on 40 units behind it | Met the pane at 402 units a second with 14 kg behind the part: 93 points of crushing damage; the pane gave where it was hit and the body went down through it (its head 18 units past the pane's plane), its gun dropped as it fell; up from its back in 3.0 s |
| A shock of 20 | The submachine gun dropped, both hands clenched, the shock as long as its damage; its picture back in 0.61 s, handed back with 20 of 40 |
| A 30 kg crate thrown at it at 420 units a second | Looked at before it hit ("comes at it at 419"); killed by it (23 damage of the 20 it had left): the body is its corpse, its hands limp |
| The server's bones, a standing citizen read every tick | Made again every seventh tick (0.105 s); the server has no `InvalidateBoneCache` |
| The switch off | 0 hooks, 0 characters, 0 bodies, the engine closed; the client's finger hook gone |

No Lua error, and nothing from the render guard but its usual line.

### The cost a tick

The PoC, 66 ticks a second, this machine (other work ran beside it: the engine's own step, which this round did
not touch, took 0.56 to 0.91 ms for one body from window to window, 0.58 in the round before):

| What | A tick |
|---|---|
| One body standing, its shapes made (0.45 s) | 1.23 ms: the engine's step 790 µs, the part before it 170, placing the ragdoll and sending the shapes 109, the state and the decision 135 |
| One body pushed about beside a wall (1.5 s) | 1.46 ms: the step 807 µs, before it 412, placing 86, the state 123 |
| The same two, the two runs before | Standing 0.87 and 1.18 ms (the step 569 and 752 µs, before it 128 and 166); pushed 1.37 and 0.92 ms (the step 909 and 608 µs, before it 238 and 153) |
| The round before, one body | 0.80 ms: the step 582 µs, 84, 57, 61 |

So this round's Lua costs a tenth to two tenths of a millisecond more a tick for each body than the round
before's, and up to four tenths for one that is pushed about (the windows differ by more than that among
themselves).

One-off costs: a takeover makes the character's 18 shapes again as plain bodies, 25 ms over five ticks (the round
before's 1.4 ms each); the ground's 625 lines, taken again every two seconds and when the body leaves the middle of
its patch, 2.2 ms; a body's 48 sweeps with their tiles, every 0.1 s while it moves and every 0.5 s while it
stands, 0.23 ms. The traces by themselves, beside a frozen plate with the body's own 18 shapes and its ragdoll in
every trace's way: a sweep 3.7 µs with the filter function, 3.9 with a list of entities in its place, 2.2 with the
brush-only mask and no filter; a line down 2.0, 3.3 and 1.8.

A correction to this round's own notes: the profile of r3d began with the takeover and had the shapes' 25 ms in
its window (0.25 ms a tick over a hundred ticks), which was read as the sweeps' cost.

## Tests

- **The module** (`delirium/native/tests/body.rs`, against the real engine, no game), besides the second round's:
  a standing body's feet go 0.2 cm in seven seconds with planted feet and 2.6 cm without, and a pushed body still
  steps; a box is a wall (1.56 m with none, 0.51 m with one of 20 cm or of 5 cm, and in a world made again), and a
  shot that passes close is felt; the takeover's ease lasts 0.16 s for a pose the fit holds and 0.50 s with a forearm
  turned a right angle; an armed attacker has the right forearm within 5.1 degrees of its chest and the gun ready 11
  times in four seconds, and none with no attacker; shot at twice, a body that dives has its hips 0.13 m up two
  seconds on and one that does not 0.96 m; the staged fall begins toward an edge and not away from it, the same
  for bodies turned 0, 90 and 180 degrees (its heading is the world's).
- **The Lua** ([`hotloader_active_harness.lua`](../../tools/tests/hotloader_active_harness.lua.md), 30 scenarios
  under LuaJIT, 12 of them this round's): the arithmetic of each piece, and in a made-up game the lift, the walls,
  the glass, the varied reactions, the weapon and the hands of a server and of a client. The older scenarios follow
  what changed. The made-up game keeps an entity's bones for a tenth of a second where a scenario says so, as the
  server does, and the way back is checked against it: with the wait, the one reading before the move or the
  body's owner taken out of the Lua, the scenario fails.
- **What must agree** ([`test_hotloader_active.py`](../../tools/tests/test_hotloader_active.py.md)): 59 functions,
  every one the server's three files call; the nine the Lua asks for before it switches on; which files are the
  server's alone and which each client's; 29 settings, every one but the trial one shown; the render guard's list.

## What was not tested

- **A listen server** with a second player, and a dedicated server. The fingers are each client's own and were
  seen on one client.
- **Firing** (`mmdhl_active_ragdoll_aim 2`) and **taking living NPCs for shots that pass**
  (`mmdhl_active_ragdoll_near_miss 2`) in the game: both run in the harness only. The pointing was seen in the game
  (a body with a submachine gun raised at the player after a near miss).
- **The third-hit drop** in the game (the probe's second and third shots passed a body that had moved, and were
  felt as shots that pass); drops at a shock, at a fall, at death and at a hit near the arm were seen, and the
  fetch.
- **Water, a long fall, the staged fall over an edge** in the game: `gm_construct`'s plaza has none of them at
  hand; the module's tests and the harness run them. A dive was seen once (the last run's pistol case).
- **A glass roof**, and the game's own breakable brushes (the harness only); the pane of the runs was the glass
  add-on's.
- **Other add-ons' weapons** on NPCs (a weapon's size is read from its hold type or its length when its class is
  not one of the game's).
- **Stairs and slopes** for the walls' lowest band and for an NPC seated on them, **doors** as they open, and
  **narrow places**.
- **What a client draws at the hand-back**, other than in still pictures: the numbers above are the server's.

## Known limits, and choices for a next round

- **The engine's own stance is still the engine's**: knees a little bent, arms hanging, whatever the animation had
  them do. The lean and the ease make the trunk agree; an arm that held a rifle comes down in the first third of a
  second. A weapon that takes two hands is dropped at the first hit for that reason (or kept in one, with the
  setting at 0).
- **A carrier's own animation still stands about 2 units over the ground** (a citizen's; a soldier's stands on
  it). This round keeps the body there, so that nothing jumps; putting the animation itself on the ground is the
  Model Hotloader's carrier's affair (`rig_animation.cpp`'s actor origin), not this feature's, and would then be
  followed here without a change.
- **A steady character whose NPC was moved after it less than 0.6 s before waits out the rest** before its picture
  sets off back (the server's kept bones and its hold on a planted foot); as a rule the NPC has stood longer.
- **A body that has gone down is the game's ragdoll**, and reacts to nothing while it lies but damage: no roll-up,
  no writhing on the ground.
- **A thin thing between two sweeps beyond 25 units** (a lamp post) is found when the body is nearer; a body thrown
  fast may pass it.
- **A pane's strength is the glass add-on's**: a tempered pane takes more than a chest at a stagger's speed. The
  setting `mmdhl_active_ragdoll_glass` scales what a body brings.
- **A living character's shapes follow bones up to a tenth of a second old** (the server's kept bones again): on a
  running NPC they trail it by as much as it runs in that time. Knowing now when the bones are made again, they
  could be carried on by the NPC's own movement since.
- Proposals, none of them built: the shapes of a running NPC carried on as said; the engine's head fitted to the
  model's head (the module has the call); vehicles as the engine's moving boxes, with its brace and its car-hit
  reactions (a car meets the shapes today); a grab at what is near when a body falls; a partial takeover (the upper
  body the engine's, the legs the animation's) for a flinch that does not stop a walk; the staged fall and the roll
  down stairs; firing and near-miss takeovers as defaults once they have been seen in play.
