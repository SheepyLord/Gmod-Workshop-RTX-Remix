# 0310: Active ragdolls, round four: a ragdoll the game's physics moves, states that last, water, and the proposals

- Status: Accepted 2026-12-02 for the fourth experiment round. The user's message of 2026-12-02 on the third round
  ([ADR 0307](0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)): "Your proposals for a next round
  are accepted. Additionally, Let's work on a round 4 improvement. The last one was a big improvement and we should
  continue. A driven source ragdoll is preferred if we currently don't have it. And the goal is to deliver a
  smooth, highly interactive Delirium active ragdoll to enhance the realism", with four points:
  1. "The downed, getting up and (active ragdoll on) characters can still easily get clipped into other objects,
     wall and ground. Optimize the collision and driving logic to prevent this";
  2. "The experience on dragging the living character / ragdoll with physics guns needs to be improved. It doesn't
     feel like a source engine ragdoll and the ragdoll is too active and unstable, or might even feel too light";
  3. "The character currently doesn't know what to do in water or when fell into water, it just sinks and lay at the
     bottom of the water";
  4. "Like the reaction delivered in the original repo. The character can spend more time on being driven by active
     ragdoll state instead of in hurry to return to the source animated state. (Like holding wound for longer). In
     some cases, the characters don't have to be put back to the source driven animation again, (like injured on
     ground but not in fully source ragdoll state yet), some limbs can also be disabled", with the engine's
     playroom as the measure.
  The proposals accepted are the third round's report's: shapes that keep up with a running character, the
  engine's head fitted to the model's, vehicles, a grab when falling, a flinch that does not stop a walk, a roll
  down stairs.
- Amended by: [ADR 0533](0533-active-ragdolls-a-characters-own-muscles.md): lying and carried by the physics gun a
  character has muscles of its own, and the engine rests (2026-12-24).
- The instructions of 2026-12-02 from the rounds before stand: an experiment, for characters spawned while the
  switch is on, off by default, inert while off, not on the Workshop page, in the changelog or on the GitHub page
  until the user decides; and "push a passed version on your own judge".
- Package only: the Model Hotloader's Lua (`active.lua`, `active_model.lua`, `active_body.lua`, `active_world.lua`,
  `active_ui.lua`, the new `active_drive.lua`, seven catalogs), the companion's list of bundled Lua, and the module
  (`delirium/native`, version 0.4.0, 64 functions; a second change to the engine's source at build time). No loader
  change.
- Report: [active-ragdoll-round4-report.md](../handover/active-ragdoll-round4-report.md).

## Context

Through three rounds the ragdoll that shows a body the engine moves was *placed*: its motion and its collisions
were off, and each tick it was put where the engine had the body. What stopped the body was the engine's own world,
a patch of sampled ground and boxes on the walls (ADR 0307). Everything the user's first three points name follows
from that:

- what the engine's world did not have, the body went through: a railing, a loose prop, a stair's edge, the floor
  under a body whose shapes are not the engine's capsules, anything during a get-up (the clip holds every part);
- the physics gun had nothing to hold. It pulled the engine's body by a spring (ADR 0305), and a spring on a body
  that keeps its balance by itself feels like neither a ragdoll nor a weight;
- water was a level told to the engine, which floats a body and has no swimming.

And the fourth: a character was handed back to its animation as soon as it stood steady, a body that went down was
the game's own limp ragdoll until it got up, and nothing a hit did lasted.

The engine offers a host two ways to run a body. In its LEAD mode it integrates the body itself and the host's
ragdoll follows; that is what the three rounds used. In its FOLLOW mode the host's physics has the body, tells the
engine every part's state before each step, and is offered the forces and torques of the engine's muscles. The
engine's own notes and its example for another physics engine say what happens then: its muscles' stiffness is
tuned for the armature its own integration has, and a host that applies their torques to plain rigid bodies sinks
or blows up.

## Decision

### 1. The game's physics moves the body

With `mmdhl_active_ragdoll_drive` at 1 (the default; 0 places the body as before) the stand-in ragdoll is a
simulated one, the game's own: motion and collisions on, the game's gravity and damping off, each body the weight of
the engine's parts that ride with it, and the game's flag that keeps a ragdoll's bodies from meeting each other.
Each tick ([`active_drive.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_drive.lua.md), the
module's `Sync`, `Step`, `Lead`):

1. the 18 bodies are read as the game's physics left them and handed to the engine;
2. the engine steps that one tick in its FOLLOW mode, from there, with its own muscles, joints and world;
3. each of the game's bodies is given a velocity and a spin for the game's next step. Never a place.

The engine's forces and torques are not used. Its integrated step has the armature in it, so what the step made of
the body is used as a motion, and the game's physics adds what only it knows: the map as it is, props, players,
vehicles, a joint's range, the physics gun.

**What is exchanged.** The engine keeps of a body its hips' place and motion and every part's turn and spin; it
joins its parts again from the hips at the start of each step, and a limb's place and velocity are worked out from
those and overwritten. So `Sync` gives the engine, on top of what its own step left, the change the game's physics
made of every body's spin against what was asked, gives the hips the change of the whole body's momentum (not
their own share of it: the game's solver closes a joint with opposite nudges on its two bodies, and with only the
hips' taken a standing body drifted), and turns a part as the game has its body where the game stopped or pushed
it; a body that did what it was told keeps the engine's own numbers. `Lead` asks
the same of the game's bodies through the game's own joints: each body the spin that turns it to the engine's pose
in one step, the hips the velocity that takes them to their place, and every other body the velocity its joint in
the game has (its parent's at the joint, and its own turn about its end of it). What is asked is then always a
motion the game's ragdoll can make.

That is the second version. The first exchanged every body's place and velocity, passed every trial against a
made-up game whose bodies had no joints, and failed in the game: a body that had fallen never came to rest (16
seconds at 300 to 560 inches a second, the game's physics taking 230 to 480 N s out of it each tick, the hips two
metres in the air at one point). Each limb's own change of velocity was asked for again in the next tick, although
the game's joints had already told every body of it, and each limb was sent to a place at a pace of its own
whatever its joint did. A made-up game with joints (the module's `tests/hosted.rs`) showed the same: a lying
body's energy crept up, a standing body wandered, a body lifted by its chest flew apart. The second version passes
those trials, and they are kept as the module's tests.

**The seat.** The engine keeps its balance by what its feet feel of its own ground, and the game's floor is not the
engine's to the millimetre. Where the game's floor holds the feet over the engine's ground the body swayed, so the
module measures it: while the body keeps its balance and the game's physics takes from a foot's way down step after
step, the engine has the body a little lower than the game has it (at most 8 cm).

**A get-up** is a clip that holds every part, so the engine leaves its FOLLOW mode for it; the game's bodies are led
to the clip's pose the same way, through their joints, at no more than 260 inches and 520 degrees a second, and a
body the game's physics stops is only pressed lightly from then on. A get-up that makes no way for a quarter of a
second is stopped, the body lies a little longer and tries again, three times.

**What a body meets** is the game's to say (`PhysicsCollide`): a prop that hits hard hurts by its weight and speed,
a long fall hurts by the speed the trunk came down with. The game's own word for a crushing or falling hit on a
driven body is refused: it counted a limb's swing as a fall.

### 2. The physics gun holds the game's body

The gun's beam takes the nearest of the 18 bodies, and each tick that body is given, after the engine's word, the
velocity that takes the held point to the beam's end (14 of the way a second) and half the spin it has. The game's
joints carry the rest along, as they carry any ragdoll's, and the engine is told what that did like any other
push. Held, the engine has the character hang as one that is carried, its trunk firm and its limbs loose; let go,
it finds its feet if it stands and breaks its fall if it does not. The gun's other button freezes the held body
(the engine takes a frozen body as held), reload frees it.

### 3. Water

A character in water at least 0.8 of its standing hips' height deep floats (the engine's buoyancy at 0.7 of its
weight and a fifth more at the chest; the game's own water lifts the game's bodies too), pedals and works its arms,
is pushed up when its hips are more than 18 units under, looks for the nearest place where it can stand within 1400
units and is pushed that way at 42 inches a second. It is neither handed back nor put down while it swims, and stays
a swimmer until the water is knee-deep (0.45); there it finds its feet, or, lying, gets up within half a second.
The surface is looked for upward from the body until it is found, however deep the body is. A living character that walks into deep water is handed to the engine for it, and a body
that rests in deep water as the game's ragdoll is the engine's again. `mmdhl_active_ragdoll_swim` (1) switches it.
The engine's own watcher for water does not run for a body a host moves, so the rule is the Lua side's.

### 4. States that last

- **Lingering** (`mmdhl_active_ragdoll_linger`, 5 s): after a hit a character stays in the engine's hands that long
  before it is handed back, by the hit and by what it has left (half for a scratch, up to three times for a hard hit
  on a character with little health), and the engine's hand on the wound stays as long (its shot reaction's hold
  time, 3 to 25 s).
- **Hurt limbs** (`mmdhl_active_ragdoll_limbs`, 1): a hit in an arm or a leg weakens that limb for the rest of the
  character's life (the engine's `injury`, 0.15 to 0.5 a hit by the damage, 0.8 at most), told again every half
  second because the engine forgets it when a behaviour starts. A character with a leg at 0.7 or more does not get
  up.
- **Wounded on the ground** (`mmdhl_active_ragdoll_wounded`, 20 %): a living body that goes down stays the engine's
  on the ground. One that went down hurt is busy with itself for a while (the engine's injured-on-the-ground: a hand
  to the wound, the legs working, a roll); one with less than the setting's share of its health left, or with a leg
  that does not carry it, does not get up: it rests as the game's ragdoll for 4 to 10 s and stirs again. The
  engine's extras that do this write the lines that keep them going into a list only its playroom read, so the
  module's build sends them on (`pins.delirium.relay`: the second change to the engine's source, said in the
  shipped notice).

### 5. The proposals

- **A flinch that keeps the animation** (`mmdhl_active_ragdoll_flinch`, 12 %): a living character shot for less
  than that share of its full health is not taken over. Its trunk's bones are turned on top of its animation, on
  the server, away from the hit and about the upright for a hit to one side, the head less the other way: there in
  0.07 s, gone in 0.6. It walks, aims and shoots on. A burst of such hits (1.5 times the share within their
  half-second memory) or a harder hit hands it to the engine as before.
- **Shapes that keep up**: the server makes an NPC's bones when the NPC thinks, ten times a second; a running one's
  shapes are now put ahead of its bones by what the NPC has moved since.
- **Stairs**: the engine's roll down stairs, which its step leaves out for a body a host moves, by the engine's own
  rule (ground more than 4 units lower 20 units ahead of a body moving over 20 units a second; at once off its
  feet, at the second look on them; once a fall), with two things added: the ground has to go on down beyond that
  (a kerb is not stairs), and the roll ends on level ground.
- **Vehicles**: a vehicle that hits a driven body hits a ragdoll, and the engine learns it like every push. Added
  is what comes before: a body in the way of a vehicle 0.7 s off braces, and a living character is handed to the
  engine 0.35 s before the hit, so it is hit as a body.
- **The engine's head fitted to the model's** is not built: with the game's physics moving the body, what meets
  the map and props is the model's own head hull.
- **A grab when falling** is not built this round. The engine's grab pins a hand in the engine's own world, and a
  body the game's physics moves needs the hold in the game (as the physics gun's is); the edge to hold has to be
  found in the game's geometry first. It is the next round's.

## Consequences

- A driven body cannot pass what the game's physics has: the measure is the game's own ragdoll.
- The body is the game's ragdoll with gravity off and its motion told every tick. Another add-on that moves a
  ragdoll's bodies meets a body that is told again a tick later.
- With the setting at 0 everything is as in the third round; the earlier rounds' scenarios of the harness run that
  way.
- The engine's world (ground, walls) is still sampled and still used: the engine's balance, its feet and its falls
  need a ground to feel.
- Two changes to the engine's source are now made at build time, both said in the shipped notice.
- 34 settings and the switch.

## Alternatives not taken

- **The engine's forces and torques on the game's bodies** (FOLLOW mode as offered): the engine's own notes say a
  host without its armature sinks or blows up, and Source's ragdoll joints have none.
- **A constraint or a shadow controller per body toward the engine's pose**: a body would still be sent to a place,
  each at its own pace, which is what failed in the first version.
- **The game's joints removed, the engine's alone** (tried in the PoC): worse balance than with them.
- **Each limb's own velocity and place exchanged** (the first version): see above.
