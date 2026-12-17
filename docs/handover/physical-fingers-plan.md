# Physical fingers and toes for imported characters: plan (2026-12-17)

Made with the user on 2026-12-17 through five rounds of questions (below) and approved by them as written the same
day ("Approve as written"). Nothing is built; P1 starts when the user asks for it. Branch
`claude/physical-fingers-plan-ae98ae`; the plan is the deliverable, merged into `main` on 2026-12-17 at the user's word (docs only).

## The request

The user, 2026-12-17: "I want to implement 1 additional feature to the importer models. Please research and ask me a
lot of question to figure out a plan with me by discussion. Don't implement yet. Extra binary modules to accelerate and
for easier implementation is okay. [...] Physical finger and toes. This part is an enhancement to the real physical
ragdoll we implemented before. The physical finger might need a split physic simulation and does not collide with other
physical objects and only react to mesh. Fingers are setup automatically, and toe (1 toe or 5 toe, if bone assignment
specify) should be setup manually per model in the model hot loader menu, and has specific rules to enable (like when
shoes are removed, 1 toe, when socks are removed, 5 toe), which we leave it for user to decide. To specify: we need to
simulate relaxed fingers accurately when this feature is enabled. Ideally it should react to the surrounding mesh
accurately, and the situation where the hand clipping into other models when hand collision is not accurate setup to
match the mesh needs to be considered."

Later the same day: "The main challenge is to be able to calculate the effect of the interaction of meshes and transfer
them as bones / mesh deformation. You can use published algorithms and methods if available."

"The importer models" are the Model Hotloader's imported characters; "the real physical ragdoll" is the Dynamic Ragdoll
Collision Joint ([ADR 0295](../decisions/0295-realistic-ragdoll-joints.md) to
[ADR 0306](../decisions/0306-ragdoll-joints-inside-the-physics-step.md) and
[ADR 0369](../decisions/0369-a-hip-folded-past-its-swing-end-is-pushed-back.md)).

## What the user decided

| Round | Question | Answer |
|---|---|---|
| 1 | Which surfaces are meshes | **Everything drawn**: the map, props' visible meshes, other characters' bodies and the character's own body |
| 1 | The hand's paddle-shaped hull | **A palm hull and a lifted drawn hand**: ragdolls spawned with the feature get a palm-sized hand shape; a drawn palm still inside a mesh is lifted out on screen, the physics unchanged |
| 1 | Where it runs in multiplayer | **Each client**, for the characters it draws; nothing networked |
| 1 | Which characters | **All Hotloader ragdolls**: Collision Joint ragdolls and the Dynamic Active Ragdoll's bodies (its hand states become targets); animated characters later, on the same code |
| 2 | Skin deformation | **Bones only**: no skin deformation planned; the finger shapes keep a margin |
| 2 | Where the native code lives | **Inside the Hotloader's natives**, a new subsystem with its own folder and tests, beside the hair world but not in it |
| 2 | Toe rules | **A manual switch only**: Off, One or Five, per model and per spawned character; nothing automatic |
| 2 | Toe setup | **On the model's page in the library**; the spawning player's setup travels with the character; saves and dupes keep it |
| 3 | Budget | **The nearest 4 ragdolls within about 10 m** get full contact physics on worker threads; the rest keep today's relaxed fingers without contact; a quality setting and a range |
| 3 | Posed hands | **A pose becomes a held target** (no sag), and contact still stops it; turning the feature off for that character gives the exact pose back |
| 3 | Rollout | **Off by default with its own switch**, inert when off; shipped for the user's in-game test; the changelog line after their verdict |
| 3 | Hand setup | **Automatic, with a view** that draws the generated shapes and axes; no per-model finger controls |
| 4 | Delivery | **Fingers first (P1), then toes (P2)**, each for the user's verdict |
| 4 | Hair and simulated clothing | **Fingers pass through them**: fingers meet skin, the map and props only |
| 4 | The foot's hull with toes on | **Kept** as it is (it reaches the toe tips like a sole) |
| 4 | What P1 must prove | **Fingers react to physics and inertia like a real relaxed hand** (the user's own words); **hands on surfaces**; **a hand on its own body** |
| 5 | Solver | **Dynamic one-way chains**: substepped position-based dynamics at 240 Hz or more |
| 5 | Pad contact | **A pad may sink 2 mm** into a surface; deeper is pushed out |
| 5 | Lift limit | **Up to 3 cm, eased**; a palm deeper than that stays, and fingers ignore surfaces they start inside |

## What exists today

- **The relaxed fingers** of the Dynamic Ragdoll Collision Joint ([ADR 0295](../decisions/0295-realistic-ragdoll-joints.md),
  [ADR 0296](../decisions/0296-realistic-ragdoll-settings-and-rest.md),
  [ADR 0298](../decisions/0298-dynamic-ragdoll-collision-joints.md); `mmdhl/anatomy.lua` and `anatomy_model.lua`). Each
  client poses the fingers of Model Hotloader ragdolls within 1,500 units, drawn only, by `ManipulateBoneAngles` on the
  carrier's 30 finger bones. A finger is three hinges about one flexion axis each (taken from the palm's side), each an
  implicit spring and damper towards a resting angle: Lee 2008's pattern scaled to Su 2005's means (MCP 45, PIP 44.5,
  DIP 21.5 degrees), plus tenodesis (Su 2005: 0.30, 0.43, 0.16 degrees per degree of wrist extension) and forearm
  supination, with Binder-Markey & Murray 2017's phalanx masses under gravity and the hand's own acceleration. Within
  600 units, one box trace at the hand, then a line trace per finger and per segment (`MASK_SOLID`, the character itself
  filtered out) turns a segment out of what it enters. Measured: 0.15-0.21 ms a frame for a moving ragdoll near the
  camera (four: 0.5-0.8 ms), on the main thread, in Lua.
  - Where it falls short: a segment is a line with no thickness; nothing spreads or turns a finger sideways; fingers
    pass through each other and through the character's own body (it is filtered out); props are met as their
    collision hulls, not as drawn; contacts that begin inside a surface are ignored; the hand's own hull does not
    follow the fingers (below).
- **The Dynamic Active Ragdoll's hands** (experimental, off by default, kept out of the README, the changelog and the
  Workshop page; [ADR 0307](../decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md),
  [ADR 0325](../decisions/0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md)): the
  server names each hand's state in one networked number (relaxed, grip, clench, spread, limp, claw, tense) and each
  client eases the fingers there by bone manipulation (`mmdhl/active_hands.lua`).
- **The Hotloader's natives** (built from a source copy, [ADR 0107](../decisions/0107-the-model-hotloaders-natives-built-from-a-source-copy.md)):
  - Every character a client draws has its own Bullet 3.25 world for hair and clothing (nanoem's PMX physics), stepped
    at a fixed 60 Hz with 10 solver iterations on a shared worker pool, asynchronous, no continuous collision detection.
  - Its scene comes from the server's capture of the game's VPhysics collision (the map and static props as triangle
    soups, moving objects as convex compounds), mirrored one way as kinematic bodies; the map and static props are left
    out by default; other characters appear as their 18 carrier hulls; render meshes are never in it.
  - The natives write only PMX bones the carrier does not drive. The carrier's 30 finger bones and its toe bone are
    driven: the Source pose overwrites them (`native/model.cpp:548-549`), and Pose bones
    ([ADR 0376](../decisions/0376-bone-scale-and-a-characters-own-bones-for-posing-tools.md)) locks them.
  - Hardware skinning is the default (rest positions with morphs applied, up to 53 bone matrices a batch); SDEF, QDEF
    and heavy fourth weights are skinned on the CPU (AVX2). `Instance::drawnVertices` can rebuild any drawn vertex
    from the rest positions and the palette. A palette post-transform per bone already carries bone scale (ADR 0376).
  - The carrier's bones are read once a frame through the engine's bone setup
    ([ADR 0286](../decisions/0286-a-carriers-current-bone-palette-in-one-native-call.md)), so a pose from the Finger
    Poser or Edit Bones reaches the natives.
  - Costs with four characters: physics 3.0 ms and skinning 1.8 ms of worker time a frame, 1.03 ms on the main thread.
- **Jolt Physics 5.3.0** is linked only into the glass module, which reads the map's brushes, displacements and static
  props from the BSP itself on the client ([ADR 0277](../decisions/0277-read-only-bsp-collision-for-glass.md)) and keeps
  game bodies as one-way mirrors ([ADR 0084](../decisions/0084-glass-one-way-interaction.md)).
- **A character's physics profile** may set a body's shape (centre, extent, style fitted, box or capsule); a profile
  layered at spawn builds and caches another carrier, as the anatomical joint ranges do
  ([ADR 0299](../decisions/0299-anatomical-joint-ranges.md)).
- **Source's own limits rule out game physics bodies for fingers**: a ragdoll has at most 24 bodies in Source SDK 2013
  (`RAGDOLL_MAX_ELEMENTS`; 32 in newer branches, GMod's value not checked) and a carrier already has 18; VPhysics'
  smallest mass is 0.1 kg against 2-20 g for a phalanx, and its contacts push both ways. The split simulation the user
  described is the only way.

## The rigs (offline survey, 2026-12-17)

Read from the user's field library (`garrysmod/data/mmd_hotloader`, read only): each cached asset's PMX (`model.bin`)
and bone list (`manifest.json`), and each rig's `rig.json`. 756 assets (two are not PMX), 289 of them with rigs (836
rigs). The scripts stayed in the session's scratch folder; nothing was written to the game.

- **Fingers: automatic setup holds.** All 289 map all 30 carrier finger bones from PMX bones (thumb 親指0-2, the others
  人指/中指/薬指/小指1-3); 14 of 8,670 are unweighted. About 200 also carry an unweighted tip bone (親指先, 人指先 ...),
  which gives the last phalanx's length; 41 have grip helpers (人指握 ...); 41 have weighted bones of their own under
  the hand (sleeves, cuffs, bracelets, rings, a game rip's extra finger tip or palm helper).
- **Toes: the carrier's toe bone is not the toes.** The carrier's `Toe0` maps to つま先, the foot IK's unweighted target,
  in 286 of 289. The bone that carries the toes is 足先EX (276 have it, 272 weighted), a PMX bone the carrier does not
  drive. 142 have five weighted toes (139 five, 3 four), and every toe chain hangs from 足先EX: the big toe 1 bone
  (102) or 2 (40), the second to fourth 2 (120), the little toe 1 (104) or 2 (34). 134 have 足先EX alone; 13 neither.
  足先EX sits a median 0.92 of the way from the ankle to the つま先 bone (10th to 90th percentile 0.67-1.00).
- **Toes under socks and shoes.** In 64 of the 70 five-toe characters with a sock material, the sock's foot vertices
  are skinned to the individual toe bones; in 80 of 128 with a shoe material, the shoe's are. Five moving toes would
  bend a sock or shoe into toes: the user's example (socks on, one toe; shoes on, none) follows the meshes.
- **How shoes and socks come off.** As parts: 191 of 289 have a shoe material (鞋, 高跟鞋, 鞋子, 靴 ...), 101 a sock
  material (丝袜, 袜子 ...); every PMX material is a carrier bodygroup (`mmdhl.IsMaterialVisible`), with presets per
  model (`bodygroups.lua`); 190 hide some part by default (high heels in 18, stockings in 16 + 9). As morphs: 158 have a
  shoe, sock or barefoot morph (`Barefoot↓` 58, `高跟鞋+` 44, `鞋 OFF` 41, `[HighHeels]` 34, `鞋子-` 13 ...). The user
  chose a manual switch over rules on these.
- **The hand's hull is a paddle.** 568 hands: 566 hulls are `calibrated_reference_convex` (two `anatomical_reference`),
  12 points, every one marked for review, confidence 0.62-0.67. Each reaches as far as the straight fingers (median 0.99
  of their reach, about twice the palm's length), is 4.2 cm thick (median; 3.6-5.0), and the thumb sticks out of its
  side by 1.7 cm (median; 0.7-3.0). Curled fingers leave the paddle's front half empty, and the thumb is outside it.
- **Sizes.** One hand skins a median 3,066 vertices (10th to 90th percentile 1,481-11,600; most 31,643), one foot's toe
  bones 2,682 (177-10,677); a whole character 73,997 (34,822-158,577; most 641,543).
- **The PoC's library** has four rigged characters: two with five toes, one with 足先EX alone, and the bundled
  character (足先EX alone).

## What the player gets

**P1, fingers** (off by default):

- The Dynamic Ragdoll Collision Joint sub-tab gains **Physical fingers and toes**: the switch (the game's host), and each
  player's own quality (Off, Relaxed only, Physical), range (about 10 m) and how many ragdolls (4).
- With it on, the fingers of the nearest Hotloader ragdolls hang, swing, lag and settle like a limp hand: under gravity,
  carried by the hand's motion, curled further when the wrist bends back. They rest on whatever is drawn near them (the
  floor, a table's edge, a sofa's cushion, another character's arm, the character's own thigh or face, the other hand)
  instead of passing through it. Fingers never push anything.
- A ragdoll spawned with the feature on has a palm-sized hand hull, so the hand rests on its palm and the fingers do the
  rest. Where a drawn palm still ends up inside a mesh (a prop whose hull is smaller than what is drawn), the drawn hand
  is lifted out by up to 3 cm.
- A hand posed with the Finger Poser or Edit Bones keeps its pose firmly, and contact still stops it. The Dynamic Active
  Ragdoll's hand states (a grip round its weapon, a loose fist) become the fingers' targets the same way; its limp and
  relaxed hands are simply passive.
- Farther ragdolls keep today's relaxed fingers, without contact.
- **Show hand shapes**, on the model's page and in the ragdoll editor, draws the generated finger shapes, palm hull and
  joint axes over the model.

**P2, toes** (the same switch):

- A **Toes…** window from the character's page in the library: the bones for one toe (足先EX) and for five toes (足親指 to
  足小指), suggested from the skeleton and changed by the player, and the model's default: Off, One or Five.
- Each spawned character has its own **Toes: Off / One / Five** in its context menu. The spawning player's setup travels
  with the character, so every client applies it; saves and dupes keep it.
- Off holds the toes still (in a shoe). One bends 足先EX, all toes together (in a sock). Five moves each toe.

## Design

### Where it runs

A new subsystem of the Hotloader's client natives (`source/mmdhl/native/hands/`, a patch of its own beside the others,
the four natives rebuilt as ADR 0107 describes), stepped on the natives' worker pool asynchronously, as the hair and
clothing worlds are. It shares their mesh, palette and scheduling code, not their Bullet world: that world runs at 60 Hz
with ten iterations and no continuous collision, sees only VPhysics shapes, leaves the map out by default, and turns any
body on a carrier-driven bone into a follower.

- Inputs each frame: the hands' and feet's drawn transforms (the carrier's palette, already read once a frame), the
  posed targets (the carrier's finger bones as Source posed them), the Active Ragdoll's hand state (a networked number
  Lua already reads), and the geometry near each active hand (below).
- Outputs: the local rotations of the finger and toe PMX bones, which `evaluatePose` takes instead of the Source pose
  for those bones (a "physics overrides Source" set per instance); and the drawn hand's lift, a palette post-transform
  like ADR 0376's bone scale. No Lua runs per frame for a hand; the main thread only reads the results.
- Lua (`mmdhl/hands.lua`, new) owns the switch, the settings, choosing the nearest ragdolls, the far tier (today's
  relaxed fingers), the view and, in P2, the Toes window and the switch per character.

### The hand model (automatic, built at a character's first use, cached with its asset)

- **Chains** from the carrier's finger bones, which every surveyed rig maps from PMX bones: thumb metacarpal, proximal
  and distal; each finger's proximal, middle and distal phalanx. Lengths from joint to joint; the last from the tip bone
  (人指先 ...) where the model has one, else from the mesh's extent along the bone.
- **Degrees of freedom**, 20 a hand: each finger's MCP flexion and spread (abduction), PIP and DIP flexion; the thumb's
  CMC on two axes 72.7 degrees apart (Hollister 1992; placed through one point at first, as MyoHand does, an estimate),
  its MCP flexion and its IP flexion. Flexion axes from the palm's side, as today; spread about the palm's normal.
- **Shapes** from the mesh (Unreal's physics-asset generator and Höll 2018 do the same): for each segment the vertices
  whose dominant weight is its bone; a tapered capsule along the bone with its radius at each end from a high
  percentile of their distances to the axis. About 60 % of a finger's soft tissue lies on the palm's side (Buchholz &
  Armstrong 1992), so each capsule keeps the pad's side as its contact side. A convex hull of the palm's vertices (those
  whose dominant bone is the hand) for finger-on-palm contact and for the lift. Pairs that already touch in the bind pose
  never collide with each other.
- **Masses and inertias**: Binder-Markey & Murray 2017's phalanx masses (index 15.8, 4.9, 1.8 g), scaled with the hand's
  length (0.108 of the stature, from Lee 2008's sample), inertias from the capsules.

### Relaxed fingers, accurately

The fingers must react to physics and inertia like a real relaxed hand (the user's acceptance test). The model keeps
everything the relaxed fingers have and adds what the literature measured since:

- **Passive joint moments**, rising exponentially towards each end of the range and small in between:
  - MCP: Knutson 2000's intrinsic double exponential plus its wrist-dependent extrinsic part (medians of eight subjects:
    the rest angle 59 degrees with the wrist extended 60, 29 at neutral, 5 with it flexed 60; stiffness at rest 0.025 to
    0.066 N m/rad, matching Shi 2020's 0.033-0.047). This carries tenodesis and the ends in one curve.
  - PIP and DIP: central stiffness from Tsakonas 2023's released relaxed fingers (index MCP 0.037, PIP 0.014, DIP about
    0.001-0.006 N m/rad, the other fingers alike), exponential ends at the anatomical limits (estimates). Kamper 2002's
    cubics are 3 to 40 times stiffer and are left out.
  - The split of tenodesis between the joints is uncertain: Su 2005 measured more at PIP (0.30, 0.43, 0.16 degrees per
    degree), the musculoskeletal models put most at MCP (McFarland 2023: 0.54 and 0.13). P1 starts from Su 2005's
    measured slopes and compares both in the tests.
  - Spread: about 0.1 N m/rad at the MCP (Tsakonas 2023), a range of about 15 degrees each way (MyoHand), narrower as the
    MCP flexes (the collateral ligaments tighten). The relaxed spread is not published: from the model's own bind pose.
  - Thumb: Domalain 2010's passive CMC moments; its MP and IP as the index's MCP and PIP (no measurement exists; Barry
    2018 does the same).
- **Couplings, as elastic elements** (ADR 0304's rule, so nothing in a hand can make energy): flexing the MCP moves the
  PIP's rest towards extension by 0.23-0.38 degrees a degree and softens it by about a third (Li 2006); a weak
  extension pull on the DIP while the PIP is under 60 degrees (the oblique retinacular ligament carries up to about 30 %
  of the DIP's passive resistance, Ueba 2011). No passive DIP-to-PIP ratio is published; the active ones (0.52-0.77) are
  not used.
- **Damping**: a damping ratio of about 0.6 at every joint, against its own stiffness and inertia (Tsakonas 2023
  measured 0.56-0.69 in every joint of every finger). Kamper 2002's absolute values are about ten times larger and come
  from stiffer measurements.
- **Gravity and inertia**: the phalanges' own weight under the server's gravity (scaled as the joints are), and the
  hand's own acceleration, smoothed and capped as today. A hand hanging palm up curls about a quarter more than palm down
  (Lee 2008).

### The solver: dynamic one-way chains

Substepped position-based dynamics (XPBD; Macklin, Müller & Chentanez 2016; "Small Steps" Macklin 2019; rigid bodies
and joints in Müller 2020):

- Each segment is a small rigid body; the hand (or the foot) is kinematic, moved by its drawn transform each substep.
- Joints as XPBD constraints: hinges for PIP and DIP, two axes for MCP and CMC, twist held; the hard anatomical limits
  as limits.
- The passive moments act along each angle's gradient (ADR 0304), linearised per substep for stability.
- Contacts as one-sided positional constraints against the gathered surfaces (below), with friction (dry skin about
  0.5: Derler & Gerhardt 2012; Seo & Armstrong 2009).
- A pad may sink 2 mm into a surface before it is pushed out, as a real pad compresses 2-3 mm (Dzidek 2017; ContactOpt,
  Grady 2021, allows the same). The backs of the fingers get less.
- Finger against finger and finger against palm or thumb, through the same constraints.
- At least 240 substeps a second, one iteration each, at most 16 a frame.
- A hand whose base and surroundings stay still for half a second, with settled fingers, sleeps and costs nothing.
- One way by construction: nothing is written to the game's physics, and the hand is never pushed by its fingers.

### What the fingers touch: everything drawn

Gathered per active hand inside a box around its reach, each source cached:

- **The map**: its brushes and displacements read from the BSP on the client (the glass module's reader,
  `glass/native/bsp.cpp`, this repository's MIT code), and static props as their render meshes at their places.
- **Props and other Source models**: render meshes from the engine's model cache (vertices and strips), rigid props at
  their matrix; NPCs, players and stock ragdolls skinned by their bones, only the triangles near the hand. Lua's
  `util.GetModelMeshes` is the fallback: under RTX a large result left to the garbage collector crashed the game once
  (`mesh-separator-plan.md`).
- **Hotloader characters, the character's own body included**: their drawn triangles near the hand, rebuilt from the
  rest positions and the palette (`drawnVertices` for a subset).
- **Left out**: vertices the hair and clothing physics move (the user's choice: fingers pass through hair and simulated
  cloth), the hand's own vertices (its shapes stand for them), the forearm close to the wrist, and what nobody sees
  (ADR 0245's rules: no-draw, alpha 0, hidden parts and bodygroups).
- **The test**: each capsule against the nearby triangles, closest points within a narrow band; a triangle counts from
  the side the capsule came from (as the hair world's `guardSurfaces` keeps a body's side), so thin and open meshes
  work.

### Hands whose hull does not match the drawn hand

- **The palm hull** (server, at spawn): with the switch on, a ragdoll is built with a hand body fitted to the palm's own
  vertices instead of the paddle, through a physics profile layered at spawn and a cached carrier (ADR 0299's route).
  Whether the fitter builds that shape (a native option) or the profile gives a box (no native change) is decided in P1
  by which matches the palm better.
- **The lift** (client, drawn only): where the drawn palm is inside a mesh (skin, the map or a prop, not hair or cloth),
  the drawn hand and its fingers move out along the way out, by at most 3 cm, eased over a few frames; the physics is
  not changed. Deeper than 3 cm the hand stays.
- **Contacts that begin inside** a surface: up to a few millimetres past the pad's 2 mm, pushed out at a capped speed;
  deeper, ignored until the two separate (the glass module's rule).

### Posed hands and the Active Ragdoll

- A finger bone whose Source pose differs from the bind pose is posed (Finger Poser, Edit Bones). Its angles become the
  target, held stiffly enough that gravity does not bend it; contact still stops it. Turning the feature off for that
  character gives the exact pose back.
- The Active Ragdoll's grip, clench, spread, claw and tense states are held targets the same way; its relaxed and limp
  states are the passive hand. Its weapon is drawn, so a gripping hand closes round the weapon's mesh. The Active
  Ragdoll stays out of the README, the changelog and the Workshop page.
- The relaxed fingers in Lua let a hand go when the natives take it (as they already do for the Active Ragdoll,
  `A.LetFingers`), so a pose is always someone else's.

### Toes (P2)

- **The setup** (the model's page): 足先EX for one toe; the chains below it for five (足親指 to 足小指, 1-2 bones each,
  found by name and by the tree under the foot), every bone changeable by the player; the model's default mode. Kept in
  the library entry, sent with a spawn, kept on the entity (networked), in saves and dupes.
- **The modes**: Off holds the toes at their bind pose. One bends 足先EX on one MTP axis (the toe chains ride along).
  Five gives each toe its MTP flexion and spread and its IP joints, 足先EX held still.
- **Passive toes**: slack near neutral, the toe flexors taking hold from 23 degrees of MTP dorsiflexion for the big toe
  and 16 for the others (Wisdish 2025); first MTP stiffness about 0.2-0.6 N m/rad, and about half again as stiff with the
  ankle dorsiflexed 20 degrees (the toes curl as the ankle bends up; not at 20 degrees of plantarflexion); ranges: big
  toe 65-90 degrees of dorsiflexion, the others about 40, 30-40 of plantarflexion. All toes weigh about 0.22 kg (OpenSim's
  Gait2392 model), shared by size; lengths from the model, checked against Patil 2017. A limp foot's toe posture is not
  published: the model's bind pose, adjusted by these curves.
- **Contact**: as the fingers, against everything drawn; the foot's hull is unchanged, so the toes ride over its sole.

### Budget and tiers

- The nearest 4 ragdolls within the range (about 10 m, 400 units) get the native solver; the others keep the relaxed
  fingers in Lua without contact; a hand moving between the tiers is eased over a few frames.
- Estimates to be measured in P1: 0.1-0.3 ms of worker time a hand in contact, under 0.05 ms of main-thread time a frame
  for all hands, nothing for a sleeping hand. Höll 2018 measured 0.6-1.5 ms for 6-32 capsule phalanges in contact with
  PhysX; the glass module's Jolt world steps 2,000 pieces in 0.31 ms. If P1 measures more, the defaults shrink.

### Off is off

The server's switch (proposed `mmdhl_realistic_ragdoll_physical_fingers`, archived, replicated, 0) acts only while the
Dynamic Ragdoll Collision Joint is on. While it is off nothing is hooked, no shape is built, the natives' subsystem does
no work, no carrier is rebuilt, and the relaxed fingers are as today. Each player's quality, range and count are their
own settings. Names are proposals until P1.

## Phases

**P1, fingers.** The hand model and its cache; the passive model and the XPBD solver; the geometry (the map from the
BSP, props and Source models from the model cache, Hotloader characters and the own body from their drawn triangles,
hair and cloth left out); the override of the finger bones in `evaluatePose`; posed targets and the Active Ragdoll's
states; the palm hull and the lift; the tiers with the Lua relaxed fingers; the settings, the view and the texts in the
seven languages; C++ tests in the natives and a LuaJIT harness for the Lua; PoC runs for the user's three scenes; a
decision record, RESEARCH.md, a report. Shipped off for the user's in-game test.

**P2, toes.** Toe chains and the passive toe model with the ankle's coupling; the Toes window and its bone suggestions;
the switch per character, networked, in saves and dupes; tests; PoC runs with a five-toe and a one-toe character from
the PoC's library; a decision record and a report.

## Tests and acceptance

- **Offline, natives** (`tests/hands_*`): the passive model against the measured hands (gravity-free rest near Neff &
  Seidel 2006's; hanging hands near Lee & Jung 2010's; MCP rest against the wrist near Knutson 2000's); a released
  finger's damping ratio near 0.6; the loops of ADR 0304 (every closed path of joint angles does next to no work: the
  couplings are passive); capsules against planes, edges, open meshes and a mesh they start inside; the 2 mm pad; the
  3 cm lift; one way (the game's physics never written); the cost of a hand with 0, 5 and 15 segments in contact.
- **Offline, Lua**: off is inert (no hook, no native call), the tiers, posed hands handed over, the settings.
- **In the PoC** (under `out\r10\poc.lock`, never the field game), the user's three scenes, each with the feature off and
  on in one launch, joint angles logged and screenshots:
  1. Physics and inertia: a ragdoll held up by the chest with the physics gun, its arm swung and stopped; the fingers lag
     and settle a little under-damped; the wrist bent back curls them, bent forwards opens them; palm up against palm
     down.
  2. Hands on surfaces: palm down on the floor; a hand over a table's edge; nothing passes through, pads at most 2 mm
     in.
  3. A hand on its own body: a sitting and a lying ragdoll with a hand on the thigh, the belly and the face; one hand on
     the other; fingers on the drawn skin, through hair and a skirt.
- Cost with 1 and 4 ragdolls near the camera, worker and main thread, against the relaxed fingers.

## Still open

- The palm hull: built by the fitter from the palm's vertices (a native option) or a box in the profile; decided in P1
  by measurement.
- The map's reader: the glass module's `bsp.cpp` shared with the Hotloader's natives or copied into them.
- Props' meshes from the engine's model cache (preferred) or `util.GetModelMeshes`.
- The thumb's CMC on two axes through one point (first) or offset as Hollister measured.
- Values the literature does not give, which stay estimates marked as such: the relaxed spread, a passive DIP-PIP
  ratio, the thumb's MP and IP stiffness and damping, the middle to little fingers' PIP and DIP curves, the toes' IP
  stiffness, each toe's mass, a limp foot's toe posture. Some primary values were read through a review or a model's
  data table (MyoHub's hand model draft) and are checked against the papers before they go in.
- Setting names and texts.
- Not in this plan, by the user's choices: skin deformation (if it comes back, the closest published method is Brunel,
  Bénard & Guennebaud 2021's contact deformers on the pads and the touched skin), rules that switch toes by parts or
  morphs, per-model finger controls, and animated characters (NPCs, player models, dancers), which can use the same
  code later.

## Sources

- Binder-Markey & Murray 2017, J Biomech 61:250-257 (phalanx masses, a passive hand simulation).
- Buchholz & Armstrong 1992, J Biomech 25(2):149-162 (segment and contact ellipsoid geometry, palmar soft tissue).
- Derler & Gerhardt 2012, Tribol Lett 45:1-27; Seo & Armstrong 2009, Ergonomics 52(5) (skin friction).
- Domalain, Vigouroux & Berton 2010, J Biomech Eng 132(7):071009 (thumb CMC passive moments).
- Dzidek et al. 2017, J R Soc Interface (finger pad deformation); Grady et al. 2021, ContactOpt (2 mm allowance).
- Höll, Oberweger, Arth & Lepetit 2018, IEEE VR (capsule physics hands, cost).
- Hollister et al. 1992, J Orthop Res 10(3):454-460 (thumb CMC axes).
- Knutson, Kilgore, Mansour & Crago 2000, J Biomech 33(12):1675-1681 (MCP passive moment with the wrist).
- Kamper, Hornby & Rymer 2002, J Biomech 35(12):1581-1589; Kuo & Deshpande 2010 (IEEE BioRob), 2012 (J Biomech 45:2531).
- Lee 2008 (Proc Japan Ergonomics Society 44:436); Lee & Jung 2010 (J Ergon Soc Korea 29:727); Neff & Seidel 2006
  (AMDO); Su 2005 (Clin Biomech 20:491-497); Shi 2020 (Front Bioeng Biotechnol 8:592637): as in ADR 0295 and 0298.
- Li, Davis, Gustafson & Goitz 2006, J Orthop Res 24(3):407-415 (MCP-PIP coupling).
- Macklin, Müller & Chentanez 2016 (XPBD, MIG); Macklin et al. 2019 (Small Steps, SCA); Müller et al. 2020 (rigid bodies
  in XPBD, SCA).
- McFarland et al. 2023, IEEE TBME 70(5):1424-1435 (the ARMS hand model, passive tenodesis).
- Patil et al. 2017, J Clin Diagn Res 11(9) (toe phalanx lengths); OpenSim Gait2392 (toe mass).
- Tsakonas et al. 2023, Healthc Technol Lett (stiffness, damping ratio and inertia of relaxed fingers).
- Ueba et al. 2011, J Hand Surg Am 36(12):1959-1964 (the oblique retinacular ligament's share).
- Wisdish, Rice & Farris 2025, J Exp Biol 228:jeb249816 (passive toe flexor torque).
- Brunel, Bénard & Guennebaud 2021, SIGGRAPH (contact deformers; not planned).
