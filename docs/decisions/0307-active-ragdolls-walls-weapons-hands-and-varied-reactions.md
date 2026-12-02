# 0307: Active ragdolls, round three: the body where the character stood, walls and glass as the engine's boxes, varied reactions, times that follow the poses, a held weapon and moving fingers

- Status: Accepted 2026-12-02 for the third experiment round. The user's report of 2026-12-02 on the second round
  ([ADR 0305](0305-active-ragdolls-body-shapes-and-get-up.md)): "Nice work, let's continue improving the experience,
  also propose your own improvements", with five points:
  1. "The ragdoll and the Delirium controls seems to have a location mismatch, with Delirium being too backward of
     the character, and the source ragdoll and NPC's reaction target are all a bit backward", and "please make the
     source NPC / ragdoll body more accurate and avoid clipping";
  2. "More variation of reactions on different / untested situations";
  3. "Use a dynamic return to animation time for different animation transition other than setting to a defined
     time, this also applied to other animation transitions";
  4. "Better handling to NPCs holding weapon (maybe if the weapon is big, it can be dropped; if small the weapon can
     be held or dropped after a few more shots), also this is related to finger animation, with some transition at
     your design. The NPC should also show finger motion other than just flat hand";
  5. "Collision to objects like glass plates".
- The instructions of 2026-12-02 from the rounds before stand: an experiment, for characters spawned while the
  switch is on, off by default, inert while off, not on the Workshop page, in the changelog or on the GitHub page
  until the user decides; and "push a passed version on your own judge".
- Package only: the Model Hotloader's Lua (`active.lua`, `active_model.lua`, `active_body.lua`, `active_ui.lua`,
  the new `active_world.lua`, `active_weapon.lua` and `active_hands.lua`, two small changes in `anatomy.lua`, seven
  catalogs), the companion's list of bundled Lua, and the module (`delirium/native`, version 0.3.0, 59 functions).
  No loader change.
- Report: [active-ragdoll-round3-report.md](../handover/active-ragdoll-round3-report.md).

## Context

The second round gave a character 18 colliders in the game's physics, made a downed body the game's own ragdoll,
got it up by a motion and blended its picture back. What it left, as the user saw it and as the measurements of
this round found it:

- **The body was not where the character was.** Four things added up.
  - *Up and down.* A Model Hotloader NPC plays its animation with its soles 2.2 units over the ground (its
    carrier's bind pose stands 2.4 over its own origin), and the engine stands a body on the ground itself: every
    takeover dropped the body 2.7 units, every hand-back popped the NPC up, and an NPC put back an inch over the
    ground stayed 0.9 units over its own height until it next walked.
  - *Backward, at once.* The engine stands with its hips 1.4 units ahead of its ankles, whatever pose it was taken
    in; a citizen's animation has them 4 units ahead (measured in the PoC). So the trunk of every body went 3 units
    back over its feet in the first half second of a takeover, with no hit at all.
  - *Backward, for good.* The NPC was put back so that its animation's hips were where the body's hips were: 3
    units behind its own feet, after every takeover (3.1 units after one takeover with no push in the PoC). This is
    the user's "the source ragdoll and NPC's reaction target are all a bit backward", and it added up.
  - *Backward, slowly.* A body the engine keeps on its feet slides away under itself: backward, 0.37 units a second
    with the carriers measured, every body tried, every floor, every friction.
- **A wall was a spike in the ground.** The engine's world was its patch of ground heights, and a sample that began
  inside something was "a wall": a cell wide, with sloping sides, up to a cell before the wall or behind it. A
  body leant into walls, stood on the slope beside one, and went through anything thinner than a cell.
- **Every hit of a kind got the same answer**, and several things the engine can do were never asked of it: its
  sets of reactions by weapon, its weak characters, its reaction to a shot that only passes, its dive, its staged
  fall over an edge, its bracing for a long fall, its water, its end of a fire, its look at a thing thrown.
- **Every transition took a set time**: 0.35 s back to the animation, a quarter second after a get-up, 0.7 s
  steady before a hand-back, 2 s lying, whatever the poses and the hit.
- **The weapon was hidden with the NPC**, and the body staggered empty-handed; a Model Hotloader carrier's
  animations do not move its fingers, so a living character's hands were flat, also round a weapon, and so were a
  body's.
- **Glass was nothing to a body**, or too much: the engine did not know of a pane, and each of the body's shapes
  met it as a prop of that part's own mass, by the glass add-on's rule for props.

## Decision

### The body stands where the character stood

- **The ground is raised under a living character.** The gap under its lower sole is measured at the takeover (the
  lowest point of its feet's hulls as they are in its pose, over the ground traced under it: by the ankle alone a
  foot that is pitched in its animation read up to 1.3 units too high, and the body stood in the air in the first
  PoC run) and the engine's ground is raised by it under that body, and by the 0.4 units the engine's feet settle
  into its ground under the body's weight; at most by the sole's height in the rig and one more (`M.Lift`;
  `W.Raise` gives the engine the sampled heights and the lift). All of it while the body is upright, none of it
  once it lies (the game's own ragdoll lies on the ground itself), a step of an inch at a time; a body gets up from
  the ground itself and stands raised again.
- **The engine leans as the animation leans.** How far ahead of its ankles the character's hips are is measured
  at the takeover, and the engine is told to lean by the difference to its own stance (its lean message;
  `M.StanceLean`). Measured with the module: an amount of 0.05 moves the hips 5.5 cm forward and 0.1 about 10.5,
  standing still; from 0.15 on the body walks, and 0.1 backward walks too: so never backward and never over 0.08.
  A shot's reaction drops the lean: it is told again every half second while the body reacts, which has the hips
  back within two seconds and costs no balance (three strengths of shot tried).
- **The NPC is put back by its feet**, not by its hips: where the middle of its animation's feet is the middle of
  the body's feet (`seat`), on the ground as its own box rests there (a tenth of an inch over it,
  `M.STAND_OVER`), not an inch over it. What is left between the two poses is the trunk's, and the blend's to
  cover.
- **The pose its picture goes back to is read once, where the NPC has waited undisturbed**, in the NPC's own
  frame, and both its seat and the pose it has there are worked out from that reading. The pose is the server's to
  say, and for a while after a move it is not the pose of where the NPC is. The server keeps an animating entity's
  bones for a tenth of a second and does not make them again when the entity is moved: read right after the NPC
  was seated, as until the first run of the package as built, the bones were those of where it had waited, and
  the picture went to a pose 4 units from where the NPC then stood (2 up, 3.5 aside) and jumped there at the
  hand-back. And the server holds a foot the animation has planted to its place in the world, letting go of it
  slowly: read an eighth of a second after the seating, one foot was still 3 units off in one takeover of two. So
  the waiting NPC follows its body's hips by steps of 3 units, not every tick, and one that was moved less than
  0.6 s ago is held still until then; a steady body's NPC has stood that long as a rule. The body is its NPC's own
  to the game's traces (its owner, as its shapes have it): the server sets an NPC's feet on what is under them,
  its traces pass what the NPC owns, and the waiting NPC had set a foot 16 units up, on the body that stands in
  for it.
- **Planted feet.** The module keeps a standing body's feet where they stand (`Engine::plant`, on by default,
  `Switches`' fifth argument): while both feet are planted and the body keeps its balance without stepping, the
  creep of each step is taken back out of every part's place. Seven seconds standing: 2.6 cm before, 0.2 cm after;
  a body that is pushed steps as it will.
- The rest of the engine's own stance (its knees a little bent, its arms hanging) is left as it is: its ease from
  the pose taken over to its own (the module's, 0.16 s for a fitted pose, up to 0.5 s for one the fit cannot
  follow) is what makes the difference small to the eye.

### Walls are the engine's boxes

- For each body, 48 sweeps of a small box out from the upright through its hips: 16 directions at three heights
  that leave no gap from over a step (19 units, so kerbs and stairs stay ground) to over the head. A box, not a
  line: a post or a railing's bar between two lines would be no wall. Each surface met that is no floor, ceiling or
  gentle slope becomes a box of the engine's world (`M.WallTiles`, the module's `Boxes`): 8 units deep behind the
  surface, its face 2 units proud of it (a model is a little thicker than the engine's body), as wide as its
  neighbours in the ring show the wall to be, and on an upright wall down past the ground and up past the head.
- What stands still is the world's: the map, brush entities that do not move by physics, frozen props, and what
  stands without the physics moving it (a pane of the glass add-on, a door). The traces take everything solid and
  a filter leaves out what moves: with the game's brush-only mask, as the second round had it, the game's own rule
  drops every entity that is no brush before a filter is asked, and a frozen prop or a pane was neither a wall nor
  ground (the first PoC run of this round: no tile on a frozen plate 40 units behind a body; the second round's
  "a frozen plate is ground to stand on" had never been true). The tiles are taken before a body's first step,
  every 0.1 s while it moves and every 0.5 s while it stands.
- A sample of the ground that begins inside something is ground as high as its neighbours, three cells in
  (`M.FillGround`): no spike beside a wall. With `mmdhl_active_ragdoll_walls` at 0 the engine is told of no walls,
  and such a sample is the wall itself, as in the second round.
- Measured in the module: a body pushed back with 90 N s went 1.56 m with no wall and 0.51 m with one, a 5 cm
  wall as a 20 cm one, and the same in a world made again; six bodies with 48 tiles each cost 393 microseconds a
  step, 328 with none.

### What breaks, breaks by the body's weight

- A tile on a pane of the glass add-on, a `func_breakable` or a `func_breakable_surf` is a wall to the engine
  until the body meets it hard. Before each step every part of the body is tried against such tiles, and against
  such a thing under the body (a glass roof): a part that closes on it at 90 units a second or more, within what it
  travels in a step and a half, is a meeting. The part that brings the most hits the thing once: crushing damage
  of half the mass times the speed squared, over 12000 (what the glass add-on reads a point of crushing damage as),
  where the mass is the part's own and a share of the rest of the body (70 % behind the trunk, 10 % behind a hand),
  scaled by `mmdhl_active_ragdoll_glass`. Not again by that body for 0.4 s. A chest of a 60 kg body at 150 units a
  second breaks a pane of the glass add-on's usual strength; a hand cracks it at most.
- What the thing makes of the hit is its own affair (a crack, a hole, a break): the walls are taken again at once,
  so a thing that broke is no wall in the very step that would have stopped the body at it, and the body goes
  through with the speed it had.
- The body's shapes pass the glass add-on's panes (`B.ShouldCollide`): one answer to glass, the body's, instead of
  eighteen parts' as props.

### Reactions vary with the weapon, the character and the moment

One setting, `mmdhl_active_ragdoll_variety` (on by default); off, every hit of a kind gets the same answer.

- A shot is answered by the engine's set for its weapon, from the hit's ammunition and damage type: a shotgun's, a
  sniper's, a rifle's or a hand cannon's, any other; and a weak character's by the weak set of the same.
- A character has traits, drawn when it is first seen: one citizen in three is weak (one soldier in ten); citizens
  are timid (the engine's passive answer to a blow); one citizen in four and one soldier in two dives when shot at
  twice.
- Each fresh agent has the engine's extra reactions of the setting, and each of the others by its own chance.
- A shock lasts as long as it was strong (0.6 to 3 s); fire is told once, and its end when neither the body nor
  its NPC burns any more; a fall faster than 6 m/s is braced for; deep water floats a body (only water 0.8 of the
  standing hips' height deep is told: told of the shallows, a body that stood in them went down and floated), and
  nobody gets up in it.
- Hit hard beside a drop of 60 units or more within 80, a character may go over the edge the way it was pushed
  (the engine's staged fall, asked for only at such an edge: by itself it would take a kerb for one). Its heading
  is in the world's own axes, whichever way the body faces: the module's test asks every way of bodies turned three
  ways, after a first trial on a body that faced the one way that hides it.
- **A shot that passes close** (`mmdhl_active_ragdoll_near_miss`, 1 by default): every shot fired is kept until
  the tick; a body in the engine's hands that one passes within 75 units of its chest, and did not hit, flinches,
  looks, and knows who shot (a diver dives at the second). At 2 a living NPC a player shoots past is handed to the
  engine for it; at 0 nothing.
- A prop of 2 kg or more that comes at a body at 220 units a second or faster is looked at, and a diver ducks.
- A character lies as long as it is hurt: its wait before it gets up is the setting's, up to twice as long with
  no health left, a quarter either way by chance, drawn when it goes down.

### Times follow the poses and the hit

- The picture's way back to the animation takes the `_blend` setting's time for poses 8 units or 45 degrees apart
  (the furthest any body moves, the most any turns), from 0.4 to 2.5 times it for nearer and further ones. The same
  rule fades the picture after a get-up (a quarter second for poses a usual step apart).
- A character stands steady for 0.5 to 1.1 s before it is handed back, by how hard its last hit was and how much
  health it has left (0.7 s before); when its NPC was moved after it less than 0.6 s ago, its picture sets off
  only when that time is over (above).
- The takeover's ease is the module's own and follows the poses already (0.16 to 0.5 s).

### A held weapon goes with the body, or falls

One setting, `mmdhl_active_ragdoll_weapons`: 1 by its size (the default), 0 always kept, 2 always dropped.

- At the takeover the NPC's weapon is put on the hand of the ragdoll that stands in for it, as the game puts a
  weapon on its owner, and is seen; at the hand-back it is the NPC's again.
- A big weapon (a rifle, a shotgun: by its class, else how it is held, else its length) falls at the first hit; a
  small one at the third, at a hit in the arm that holds it, at a shock, at a blast or when the body goes down; any
  at death. The game drops it; it is moved from the hidden NPC's hand to the body's and set moving as the hand
  moved. An NPC the map forbids to drop weapons keeps its own, unseen.
- "In the arm" is within 4 units of that arm's line, from the shoulder to past the wrist: by "the arm's joint is
  the nearest of all" a pistol held before the chest made every shot to the chest one in the arm (the first PoC
  run).
- Handed back without it, the NPC goes for a weapon that lies within 400 units (the game's own schedule for a
  weapon on the ground; in the PoC a citizen had its pistol in its hand again within a few seconds).
- A character's shapes pass weapons: an NPC that went for the pistol it had dropped kicked it away with its own
  foot's shape (the first PoC run).
- **Who hit it** (`mmdhl_active_ragdoll_aim`): a body looks at whoever hit it last or shot past it, while that one
  lives, is hated by the NPC and the hit is under four seconds old (the engine's attacker). One that kept a pistol
  or a submachine gun points it there (1, the default; in the module's test the forearm came within 5 degrees of
  the attacker's chest and the gun was ready 11 times in four seconds). At 2 it also fires when the engine says the
  gun is on its mark and the forearm is within 12 degrees of the target: the NPC's own shot, with the game's damage
  for its NPCs. At 0 it looks at no one.

### Fingers move

One setting, `mmdhl_active_ragdoll_fingers` (on by default).

- The server names what each hand of a character does in one networked number on the entity: relaxed, a grip, a
  clench, spread, limp, a claw. A living NPC that plays its own animation has a grip on what it holds (both hands
  on a big weapon); a body has what its phase and the engine's state say: spread for a moment after a hit, while it
  breaks a fall and while it gets up, a clench in a shock, a claw while it burns, limp when it is down or dead, and
  the hand that holds a weapon keeps its grip.
- Each client moves the fingers there with bone manipulation, as the Dynamic Ragdoll Collision Joint poses a lying
  ragdoll's: each joint's angle in a relaxed hand (that feature's measured hand) scaled by the state, within the
  joint's limits, eased at the state's own speed (a hand that breaks a fall opens fast, one that goes limp sinks),
  and a relaxed hand near the eye is never quite still. A character that changes faces keeps its fingers: the body
  starts from the NPC's angles and the NPC from the body's.
- A hand something else posed is left alone; a dancer of the Advanced MMD Animation Player is not named at all; a
  body that is the game's own ragdoll is the Dynamic Ragdoll Collision Joint's where that feature is on.

### Off is still off, and the experiment's limits stand

- While the switch is off nothing of this runs: no hook (the client's finger hook is the switch's), no timer, no
  networked number, no bone touched, the module not loaded. The harness's `off_is_inert` checks it in both realms.
- Only characters spawned while the switch is on, citizens and Combine soldiers, single player or a listen
  server's host, as before.
- A module of an earlier round (a game not started again after the update) is refused with a word for the settings
  page, as before: the Lua asks for the third round's functions before it switches on.

## Consequences

- Seven more settings (28 in all, one without a row), three more Lua files in the part (two the server's alone, one
  each client's), the module at 59 functions.
- The tick does more for each body: up to 48 sweeps every 0.1 s while it moves, one finger number a tick, a look
  for things thrown every 0.2 s and for water twice a second. Measured in the PoC: see the report.
- The glass add-on is asked nothing new: a body's meeting is ordinary crushing damage to its pane.
- A weapon on a stand-in ragdoll is still the NPC's (its owner): an add-on that reads an NPC's active weapon sees
  it; one that reads where it is sees the body's hand.
- The module's README, the notes beside each file and the harness follow; the harness has twelve more scenarios
  (30 in all) and the crate's test checks the pointed gun, the dive and the staged fall's heading.

## Alternatives not taken

- **Leaving walls to the body's shapes.** The shapes pass the map (they would be pushed out of it every tick, and
  the push handed to the engine as a hit), so only the engine can know of a wall.
- **Lines instead of sweeps.** Cheaper, and blind to anything thinner than the gap between two lines.
- **A list of the body's own things for each trace to pass, in place of the filter function.** Tried, on the reading
  that the filter's calls for the body's own 18 shapes were what a tick's sweeps cost: measured by themselves, a
  sweep takes 3.7 microseconds with the function and 3.9 with the list. What had cost was the takeover itself (the
  shapes made again as plain bodies, once), which the first profile had in its window.
- **The NPC seated first and its pose read there an eighth of a second later**, once the server's bones are those
  of the seat. Tried, in a run of the package as built: every bone on the NPC's own within a tenth of a unit in one
  takeover, and in the next a foot still held to where the NPC had stood before. Waiting out the foot there would
  have kept every character standing most of a second longer.
- **Growing the shapes to the skin.** Asked for as "more accurate": the hulls were measured against the bones they
  ride (no hull was found smaller than its body's skin in the rigs at hand), and the clipping the user saw is the
  walls' and the lying body's, which this round and the second address. Left for a report with pictures.
- **The engine's head fitted to the model's** (the module has the call): no evidence yet that it matters once a
  lying body is the game's own ragdoll.
- **Firing by default.** A staggering character that shoots back changes a fight more than an experiment should
  without being asked: it points by default, and fires at the setting's 2.
- **Taking a living NPC for every shot that passes** by default: it would hand over half a squad at every burst.
  At the setting's 2.
- **One hand state for both hands, or finger angles sent from the server.** Two states in one number cost a
  networked integer; angles would cost thirty numbers a character a tick for what a client can ease by itself.
