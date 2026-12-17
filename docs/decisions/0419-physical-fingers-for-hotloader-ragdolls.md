# 0419. Physical fingers for Model Hotloader ragdolls

- Status: Accepted 2026-12-17, merged into `main` at the user's word (first numbered 0418 on its branch, renumbered at
  the merge: 0418 is the RTX joiners' client Lua size limit). P1 of the plan the user approved the same day ("Approve as written",
  [physical-fingers-plan.md](../handover/physical-fingers-plan.md)), built on their "Start P1 here". Off by default and
  out of the changelog, the README and the Workshop page until the user's in-game verdict.
- Adds to [ADR 0295](0295-realistic-ragdoll-joints.md) (the relaxed fingers),
  [ADR 0298](0298-dynamic-ragdoll-collision-joints.md) (the Dynamic Ragdoll Collision Joint) and
  [ADR 0304](0304-passive-ragdoll-joints.md) (passive joints); the toes are P2 and get a record of their own.

## Context

The Dynamic Ragdoll Collision Joint gives a Model Hotloader ragdoll's fingers a relaxed pose in Lua (`anatomy.lua`): a
rest that follows the wrist, a little sag under gravity and a trace that stops a fingertip at a surface. A finger there
is a set of angles, not a body: it has no inertia of its own, cannot rest on a cushion's curve or another character's
arm, and the hand body is the fitter's paddle, which reaches past the fingertips, so a ragdoll's hand lies on the
paddle's edge and the drawn fingers pass through what is under them.

The user asked for fingers that react to physics and inertia like a real relaxed hand and to the meshes round them, with
the hand's clipping considered where its collision does not match its mesh; the interaction between meshes was "the
main challenge", with published methods welcome (2026-12-17). Five rounds of questions settled the design
([physical-fingers-plan.md](../handover/physical-fingers-plan.md), "What the user decided").

## Decision

Each client simulates the fingers of the nearest Model Hotloader ragdolls in the Hotloader's client natives
(`source/mmdhl/native/hands/`), as bones only, and draws them; nothing goes to the game's physics.

- **The hand model**, built at a character's first use from its carrier rig and mesh and cached with the model: the 15
  segments of the carrier's finger bones, their flexion axes from the palm's side (the thumb's tilted towards the palm),
  spread axes for the knuckles and the thumb's base, lengths from joint to joint and the last from a tip bone or the
  mesh, tapered capsules from each segment's own vertices (90th percentile of their distance to the bone's axis near
  each end), a palm box, and the bones a hand owns (left out of its own contacts).
- **Relaxed, accurately**: rests at the measured relaxed posture (Lee 2008's medians), moved by the wrist's extension
  as Su 2005 measured (tenodesis), stiffness at rest from Tsakonas 2023's released fingers (index MCP 0.037, PIP 0.014,
  DIP 0.004 N m/rad), ends rising exponentially (Knutson 2000's rates), the MCP-PIP and PIP-DIP couplings as elastic
  elements (Li 2006; Ueba 2011's oblique retinacular ligament), so nothing in a hand can make energy (ADR 0304's rule),
  a damping ratio of 0.6 (Tsakonas 2023's 0.56-0.69), Binder-Markey & Murray 2017's masses scaled with the hand's
  length, and the realm's gravity, against which the joints' moments are scaled as the ragdoll joints' are.
- **The solver**: substepped XPBD (Macklin 2016, 2019; Müller 2020): each segment a small rigid body, the hand
  kinematic at its drawn transform, at least 240 substeps a second and at most 16 a frame, two passes a substep (joints,
  limits, contacts last). The passive moments act as implicit impulses on each joint's own subtree.
- **What a finger touches is everything drawn near the hand**: the map's brushes and displacements read from the BSP on
  a worker (a reader of the collision lumps with a triangle tree), the map's static props and the entities near a hand
  as their render meshes (`util.GetModelMeshes`, one model at a time, with the Mesh Separator's settle under RTX), rigid
  ones placed by their matrix and skinned ones by their bones, and every Model Hotloader character's drawn triangles,
  the ragdoll's own body included, less its own hand, hair and clothing the physics moves and what is hidden. Contacts
  are capsule against triangle from the side the segment came from, with friction 0.6 and 0.5; a pad may sink 2 mm (the
  back 0.5 mm); a contact that begins inside is pushed out at 5 cm/s when shallow and left alone when deep.
- **The hand's own shape**: a ragdoll spawned with the feature on gets a palm-sized hand body (the fitter's
  `palmHands`: the hand hull's points past the knuckles brought back to the knuckles' plane), so it rests on its palm;
  where the drawn palm still sinks into what it touches, the drawn hand is lifted out by up to 3 cm, eased, and deeper
  it stays.
- **Posed hands**: a hand the Finger Poser or Edit Bones posed is held at its pose stiffly, and contact still stops it;
  the Dynamic Active Ragdoll's grip, clench, spread, claw and tense hands are held the same way, its relaxed and limp
  hands are passive.
- **The tiers**: each player's own range (400 units) and count (4 ragdolls); the others keep the relaxed fingers of
  ADR 0295. A still hand with settled fingers among still surfaces sleeps.
- **Off is off**: the host's switch `mmdhl_realistic_ragdoll_physical_fingers` (0) acts only while the Dynamic Ragdoll
  Collision Joint is on; while either is off, or a player's quality is Relaxed only, nothing is hooked and the natives
  do nothing.

## Departures from the plan

- **Meshes through Lua only.** The plan named the engine's model cache with `util.GetModelMeshes` as the fallback; P1
  uses `util.GetModelMeshes` alone, one model a third of a second, each kept in the natives by model and body groups.
- **Synchronous steps.** The hands step in the natives' parallel frame preparation, after the pose arrives, not across
  frames as the hair and clothing worlds do: a hand is the frame's.
- **Finger against finger.** Only the thumb meets the other fingers, and every finger the palm: neighbouring fingers'
  capsules overlap at the bind pose of most rigs, and their contact fought the spread springs, so a hand never slept.
- **The thumb's base** turns on two perpendicular axes, not Hollister 1992's 72.7 degrees.
- **The view** (Show hand shapes) draws over the simulated ragdolls in the world, not on the model's page.

## Consequences

- Each simulated hand costs worker time while it moves and next to nothing once asleep or among unchanged surfaces;
  in the PoC (the report) one ragdoll's hands took 0.3 ms of worker time a frame, and a pile of five ragdolls ran at
  44-62 frames a second against 82-89 with the fingers off, by how tangled it lay. The map is read once a map, on a
  worker.
- A hand's surfaces come from a box fixed to the hand (its palm and its fingers' reach), kept while the hand and what is
  near it are unchanged; each segment tests the 64 triangles nearest to it.
- A ragdoll spawned while the switch is off keeps the paddle hand: its fingers still simulate, and the paddle still
  holds the hand above what is under it.
- `util.GetModelMeshes` costs the main thread once a model; a model the client cannot read is never asked again.
- Fingers never push anything, and nothing is networked: each client's fingers can differ.

## Alternatives

- **Fingers as VPhysics bodies on the server**: the user chose each client, one-way (2026-12-17); bodies on the server
  would collide with everything and cost every client the network.
- **The hair and clothing world (Bullet)**: it sees only VPhysics shapes, runs at 60 Hz without continuous collision
  and turns any body on a carrier-driven bone into a follower.
- **Reduced-coordinate chains (Featherstone)**: exact for a chain, but the contacts, the couplings and the self-contacts
  are simpler and steadier in XPBD's maximal coordinates with small steps.
