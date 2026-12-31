# active_model.lua

Both sole height and ground probes ignore incomplete hull points and
coordinates that would become infinite on the way to the physics engine.

The shared model contains the three leg-contact values and the time envelopes for acute expressions and lingering soreness. The hit envelope carries the peak into a gradual release. Repeated hits update the existing soreness, which can follow the character onto its next carrier.

The data and the arithmetic of the Dynamic Active Ragdoll
([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md),
[ADR 0305](../../../../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md),
[ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)), free of the game's API so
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
- In a driven server bind the [arm clearance check](active_drive.lua.md) supplies a separate
  outward slope only for an overlapping forearm or hand. `M.StandArm` turns a copy of the three
  original frames about the shoulder. The fit and the generated standing target use that same copy.
- `M.RigTriple` checks three coordinates representable as finite single-precision values.
  `M.ElbowLimits` converts accepted numeric strings before passing the six values to the native bridge. `M.KnownLimits` accepts a range
  only when both triples are complete and each lower bound is at or below the upper bound.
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
    (25; 40 until the fifth round). A 30 kg crate tossed at 300 units a second against 47 kg: 20; a 10 kg melon at
    600: 36; a crate pushed at 100: nothing; a car at 600: a kill;
  - `M.Meets(...)`: whether a player and a character touch (their boxes, their feet) and how fast the player
    closes on it; `M.RunPush(speed, least, scale)`: the push of a player who ran into it (48 N s at 250 units a
    second, 76 at a sprint), nil under the least speed;
  - `M.NearestBody(pose, x, y, z)`: the body nearest a point, for where a hit landed.
  - `M.GunRise(rise, band)`: how far the point the physics gun holds goes up or down for a beam's end raised or
    lowered by `rise` since the gun took a character that is on its feet (nothing within the band, what is over it
    beyond; ADR 0321).
- **Decisions:** `M.S` names the module's 35 state numbers. `M.Decide(st, s, now, o)` says what to do with a body
  the engine moves: nothing, `fault`, `release` (a limp body at rest, slow for a while, or driven too long, and not
  pulled at), `down` (not balancing, fallen or lower than `M.DOWN_UPRIGHT` of its standing height, slow for the
  down time and not pulled at: it is the game's own ragdoll from then on), `handback` (a living NPC balancing,
  upright, steady, past the least time and not pulled at), `risen` (its get-up motion is over, or, helped up by the
  chest, its hips are at `M.RISEN` of its standing height) or `rise_failed`; nothing while its picture goes back to
  its animation. A state's own `settle` stands for the usual seconds before a hand-back (`M.SettleTime`).
  `M.DecideDown(st, speed, now, getup, held)` says when a body that lies as the game's ragdoll gets up: slow (under
  `M.DOWN_SLOW`) and unheld for the get-up time.
- **The third round (ADR 0307):**
  - where a living character stands: `M.Lift(gap, sole)` (how far the engine's ground is raised under it: the gap
    its animation leaves under its lower sole and `M.LIFT_SINK`, the 0.4 units the engine's feet settle into its
    ground under the body's weight; never over its sole's height and one more, nor over `M.LIFT_MOST`),
    `M.LiftShare(upright)` (all of it upright, none of it lying), `M.LiftNext(has, want)` (a step of
    `M.LIFT_STEP` at a time), `M.STAND_OVER` (how far over the ground an NPC's own box rests) and
    `M.StanceLean(ahead)` (the amount of the engine's lean message for a character whose hips are `ahead` units
    ahead of its ankles: the engine's own stance has them `M.STANCE_AHEAD`, 1.4; never backward, never over
    `M.LEAN_MOST`, 0.08: from 0.15 on the body walks);
  - the ground: `M.FillGround(heights, unknown, cells, wall, passes)`: samples that began inside something take the
    highest of their four neighbours, a ring of cells a pass (`M.FILL_PASSES`, 3); what lies deeper stays a wall;
  - walls: `M.RingBand(ring, h)` (the heights each of the three rings of sweeps takes, the lowest from over a
    step of `M.TILE_STEP`, 19) and `M.WallTiles(hits, base, h, out, which)`: a box of the module's `Boxes` for each
    surface met, behind it and its face `M.TILE_SKIN` (2) proud of it, as wide as its neighbours in the ring show
    the wall to be, the lowest ring's down past the ground and the highest one's further up on an upright wall; a
    surface that faces up or down more than `M.TILE_FLAT` is no wall;
  - what breaks: `M.TileMeets(...)` (whether a part is about to meet a tile, and how fast: at `M.GLASS_GATE`, 90
    units a second, or more), `M.GlassMass(i, own, weight)` (the part's own mass and a share of the rest of the
    body: 70 % behind the trunk, 10 % behind a hand) and `M.GlassDamage(mass, closing, scale)` (the meeting as
    crushing damage, which the glass add-on reads as 12000 of its energy a point: a chest thrown at a window at 150
    breaks a pane of its usual strength, a hand does not);
  - variety: `M.ShotSet(bits, damage, ammo, weak)` (the engine's set of reactions for a shot), `M.ReactionBits(base,
    rolls)` (the extra reactions of one takeover, each by its chance in `M.REACTION_CHANCE`), `M.ShockSeconds`,
    `M.GetUpWait(base, share, roll)` (longer the less health is left, a quarter either way by chance),
    `M.PassBy(...)` (how near a shot passes a point; `M.NEAR_MISS`, 75), `M.FallHeading(dx, dy)` (the staged fall's
    heading for a push: 0 to 1 of a turn in the world's own axes, 0 being -y and a quarter +x, as the module's test
    found it) and `M.LedgeAhead(...)` (whether the sampled ground drops 60 units or more within 80 that way), and
    the constants for traits, a long fall and things thrown;
  - transitions: `M.PoseApart(from, to)` (the furthest any body moves and the most any turns) and
    `M.BlendTime(far, turn, base)` (the seconds a picture takes: `base` for poses `M.BLEND_FAR` units or
    `M.BLEND_TURN` degrees apart, between 0.4 and 2.5 times it), `M.SettleTime(base, damage, share)`;
  - weapons: `M.WeaponSize(class, hold, length)` (`small` or `big`, by the weapon's class, else how it is held,
    else its length), `M.ArmHit(pose, x, y, z)` (whether a point is on the right arm: within `M.ARM_NEAR`, 4, of the
    line from shoulder to elbow, from elbow to wrist, or of the hand) and `M.WeaponFate(mode, size, event, hits,
    arm)` (`keep` or `drop`);
  - hands: `M.HAND` (seven states: relaxed, grip, clench, splay, limp, claw and, from the fifth round, tense, a
    loose fist), `M.HandCode(left, right)` and `M.HandOf(code, side)` (both in one number),
    `M.HandStates(o)` (the two hands' states for a character's phase, what it holds and what happens to it),
    `M.HAND_CURL` and `M.HandTarget(state, joint, rest, lo, hi, bindFlex)` (a joint's angle for a state: its angle
    in a relaxed hand scaled, within its limits; the thumb's in degrees from the bind pose, a table of its own), `M.HAND_RATE` and `M.HandEase`. A relaxed hand is the resting curl
    itself and a limp one a little more (0.7 and 0.8 until the fifth round); a character's hands are tense for
    `M.HAND_TENSE` seconds after a hit, while it is carried by the physics gun and while it lies hurt, open only
    where a hand meets the ground.

## The fourth round

[ADR 0310](../../../../../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md). Each of these is a function of numbers alone, like the rest of the file:

- `M.Decide`: a phase `floor` that ends in `floor_done` after `st.floorFor`; a swimming body (`st.swim`) is neither
  put down nor handed back; a hand-back waits for `st.linger` and never comes for a character that stays down
  (`st.stay`); a get-up that is blocked says `rise_blocked`.
- `M.FallDamage(speed,full,scale)` starts smoothly above 460 Source units/s and reaches full health at
  860 on a hard torso landing at the default scale. [Landing decisions](life_landing.lua.md) measure
  contact speed and apply the support and body part factors.
- `M.SupportGap` gives the ground callback a fifth argument, the physics body index. Its first three
  results are the overall and individual foot gaps. The remaining four identify the body and world
  coordinates of the hull point with the least clearance.
- `M.RISE_BLOCKED`, `M.RISE_BLOCKED_FOR`, `M.RISE_AGAIN`, `M.RISE_TRIES` (8 units, 0.25 s, 1.5 s, 3): a get-up
  that makes no way.
- `M.Linger(seconds, amount, share)`: how long a character stays in the engine's hands after a hit of `amount` with
  `share` of its health left: half the setting for a scratch on a healthy one, up to three times (`M.LINGER_LEAST`,
  `M.LINGER_MOST`). `M.WoundHold(linger)`: the hand on the wound, 3 to 25 s.
- `M.LIMB_OF_BODY` (which of the engine's four limbs a body belongs to), `M.LIMBS`, `M.Injure(was, amount, full)`
  (`M.INJURY_PER`, 1.5, times the share of health a hit took, 0.15 to 0.35 a hit, 0.8 at most; until the fifth
  round twice the share and up to 0.5), `M.LegsOut(hurt)` (a leg at `M.LEG_OUT`, 0.7, does not carry: a citizen's
  after two pistol shots).
- `M.FloorTime(wait, hurt, stays, roll)` and `M.RestTime(roll)`: how long a body is busy on the ground and how long
  it rests (`M.FLOOR_HURT`, `M.FLOOR_SPELL`, `M.REST_LEAST`, `M.REST_MOST`); `M.FLOOR_AGAIN`.
- `M.Flinches(amount, sum, health, full, limit)`, `M.FlinchDecay(sum, dt)`, `M.FlinchLean(share, limit)`,
  `M.FlinchCourse(t)`, `M.FlinchTime()`, `M.FLINCH_BONES`, `M.FLINCH_TWIST`, `M.FLINCH_ARM`: the flinch of a living
  character that keeps its animation.
- `M.ShapeLead(dx, dy, dz)` with `M.LEAD_MOST` (48): how far a running character's shapes are put ahead of its
  stale bones.
- `M.CarHits(px, py, vx, vy, reach)` with `M.CAR_SPEED`, `M.CAR_AHEAD`, `M.CAR_AGAIN`, `M.CAR_TAKE` (150 units a
  second, 0.7 s, 1.5 s, 0.35 s): the seconds until a vehicle is on a character, or nothing.

## The fifth round

[ADR 0325](../../../../../docs/decisions/0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md):

- `M.HitGroup(body)` with `M.HITGROUP_OF_BODY`: a hit's group by the body part it hit where the model's hitboxes say
  nothing of that part (head, chest, stomach, arms, legs; a collarbone is the chest); `M.HIT_TRACE` (8 inches): how
  far along a shot's line its place on a body is looked for.
- `M.STIR` (0.95 s): about how long a lying character's answer to a hit takes.
- `M.FACE_EVERY`, `M.FACE_CHANGE` (0.05 s, 0.002): a waiting NPC's face going to its body.
- `M.REACTION_CHANCE`: the arms windmilling and the arms out to a push now for three characters in four and seven in
  ten (a half and a third until then).

The round of 2026-12-24 ([active.lua](active.lua.md), "Alive"):

- `M.SHOULDERS`, `M.ELBOWS`, `M.WithShoulders(profile, hard)`: the joint ranges of a moved NPC's collarbones and upper
  arms, put into a physics profile in every axis the player did not set. A carrier's own hold two of fifteen everyday
  places of an arm. Its elbows are hinges (12 degrees about the forearm's length): the anatomical ranges (`hard`) allow
  90, and since the game's joint turns a body about x first, that folds an elbow to the side.
- The same profile now leaves more room toward the side where each arm hangs and less where the elbow folds
  above the head. Only new builds get these hard limits. The joint code also limits elevation on cached carriers
  ([anatomy_model.lua](anatomy_model.lua.md)).
- `M.WithoutShoulders(profile)`: the profile less those ranges, for the physics editor, which neither shows nor saves what
  a setting gave.
- `M.RiseSoft(st, pose, from, now, dt)`, `M.RISE_SLOW`, `M.RISE_FAST`, `M.RISE_FREE`: how fast a get-up takes a body upward.
  The module lifts all of a body whose clip would put one joint under the floor beneath its hips (a hand over the edge of a
  stair, a leg that folds out from under it): 4 to 15 inches in a sixth of a second. A body the game's physics moves is
  taken up at 14 inches a second at first; the game's own floor holds what comes down on it.
- `M.FallShare(part, left, weak)`, `M.ShotSteps(...)`, `M.LegHolds(...)`: whether a shot takes a standing character down
  (by the share of its health it took and what is left), after how many steps, and when a shot leg gives way.
- `M.BLEND_ORDER`, `M.BlendStaged(joints, from, to, k, out, roll)`, `M.BLEND_LATE`: the way back to the animation, the head
  first, the legs and the trunk next, the arms and hands last, every body on its parent's joint.
