# active_model.lua

The data and the arithmetic of the Dynamic Active Ragdoll
([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md),
[ADR 0305](../../../../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md)), free of the game's API so
that [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md) runs it
under LuaJIT. [active.lua](active.lua.md) includes it and applies it in the game. Lengths are inches and angles
degrees, as the game has them; body `i` (0 to 17) is PhysObj `i`, as in `anatomy_model.lua`.

- **Which bone is which part:** `M.BODIES` (the carrier's 18 physical bones), `M.BONES` (a carrier bone to the
  engine's part it turns with and the joint its place gives the fit), `M.PART_OF_BODY` and `M.BODY_OF_PART`. The
  engine's body has 21 parts: the hips, three a leg, four up the spine, the neck, the head, four an arm. The
  spine's first three bones (Spine, Spine1, Spine2) turn parts but give no joint: a carrier's Pelvis bone lies 8 cm
  over its hip joints and its first spine bones on the Pelvis, where the engine's body has neither, and the module
  seats those joints itself from the hip joints and the collarbones.
- **`M.Skeleton(rig)`:** a rig (rig.json) as the module's `Body` takes it: the 18 physical bones and every bone
  between one of them and the root, parents first, with `slot` (where each body's bone is). Refuses, with the
  reason, a rig with no bones, a body on another bone than its own, a missing body, a body above the hips, bones
  out of order or in a circle.
- **`M.Sole(rig)`:** the model's own ground in the rig's space: the lowest point of its foot bodies' hulls
  (`rig.bodies`). A carrier's bind pose need not stand on z 0 (an NPC carrier's is 2.4 inches up). With no hull, or
  one that makes no sense, a little under the lowest bone of the feet.
- **`M.NextDrop(drop, off, ...)`:** how much lower (or higher) the fit's ankles are tried next so that the engine's
  soles are the model's; nil when they are within `M.SOLE_NEAR` (0.2 inches). The second try on is a secant step;
  `M.SOLE_MOST` caps it, `M.SOLE_TRIES` (4) ends it.
- **`M.Bind(rig)`:** the 18 bodies' bind frames, the character's forward, left and up, how high the hips stand over
  the ankles and the ankles over the sole, and the skeleton. **`M.Stand(bind)`** is the bind pose with each arm
  hanging, a little out; **`M.StandSkeleton(bind)`** the skeleton with its arms so: the engine's body is fitted in
  that pose, which makes it the pose its muscles hold when nothing else asks. **`M.Place`** puts 18 model-space
  frames into the world (the hips over a point, the model's sole at a height, facing a yaw), **`M.Facing`** reads
  the yaw a character faces from its hips' angles (nil on its back or its face), **`M.Blend`** is a pose between
  two.
- **Damage:** `M.Kind` (the game's damage bits as `shot`, `blast`, `blow`, `shock`, `fire`, `crush`, `fall`, or nil
  for what muscles do not react to), `M.EngineHealth` (the engine's figure from 0 to 200: 100 and over staggers and
  stays up, under 100 goes down, 0 is a kill; a living character stays at 100 and over until its health falls
  under the knock-down share), `M.ShotPush`, `M.BlowImpulse` (newton seconds from the game's damage force) and
  `M.Blast`.
- **Ground:** `M.PatchOrigin` (the patch's corner on the cell grid) and `M.PatchStale` (whether a patch still
  serves hips that have moved or risen, and how old it may be).
- **Body shapes (ADR 0305):**
  - `M.PickShapes(list, most, range)`: which living characters carry shapes while nothing has touched them: the
    `most` nearest to a player within `range`; one that has them keeps them until another is nearer by
    `M.SHAPE_KEEP` (150 units), so two about as far away do not swap every half second;
  - `M.TouchImpulse(mass, was, now)`: what a prop lost to a character's shapes along its own way, in newton
    seconds; nothing for a prop that stood still (under `M.TOUCH_REST`, 20 units a second: the character walked
    into it) or was sent on faster. `M.Touch(felt, since, impulse)` adds it up, fading by half every
    `M.TOUCH_FADE` (0.12 s);
  - `M.ImpactDamage(speed, mass, weight, scale)`: what a thing that hits a character costs it in health, from the
    energy of the meeting: the first `M.IMPACT_FREE` (40) joules are free, then a point every `M.IMPACT_JOULES`
    (40). A 30 kg crate tossed at 300 units a second against 47 kg: 12; a 10 kg melon at 600: 23; a car at 600: a
    kill;
  - `M.Meets(...)`: whether a player and a character touch (their boxes, their feet) and how fast the player
    closes on it; `M.Shove(speed, least, scale)`: the push of a player who ran into it (48 N s at 250 units a
    second, 76 at a sprint), nil under the least speed;
  - `M.NearestBody(pose, x, y, z)`: the body nearest a point, for where a hit landed.
- **Decisions:** `M.S` names the module's 35 state numbers. `M.Decide(st, s, now, o)` says what to do with a body
  the engine moves: nothing, `fault`, `release` (a limp body at rest, slow for a while, or driven too long, and not
  pulled at), `down` (not balancing, fallen or lower than `M.DOWN_UPRIGHT` of its standing height, slow for the
  down time and not pulled at: it is the game's own ragdoll from then on), `handback` (a living NPC balancing,
  upright, steady, past the least time and not pulled at), `risen` (its get-up motion is over, or, helped up by the
  chest, its hips are at `M.RISEN` of its standing height) or `rise_failed`; nothing while its picture goes back to
  its animation. `M.DecideDown(st, speed, now, getup, held)` says when a body that lies as the game's ragdoll gets
  up: slow (under `M.DOWN_SLOW`) and unheld for the get-up time.
