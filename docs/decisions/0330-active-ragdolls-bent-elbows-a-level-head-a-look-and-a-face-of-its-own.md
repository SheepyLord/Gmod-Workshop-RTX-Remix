# 0330: Active ragdolls: bent elbows, a level head, a look of its own at each hit, and a face and eyes on the body

- Status: Accepted 2026-12-03. The user's message of 2026-12-03 on the fifth round
  ([ADR 0325](0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md)):
  "1. Fix the straight elbows in reactions too
  2. Adopt the rpe addon, make the facial reaction and eye tracking persistent on the character (like in reaction and
  physics gun grabbing), an uncomfortable / painful face should be shown.
  3. In reaction, the character always point their head down, this needs more variety". The rpe add-on is the user's
  own Enhanced Entity Animation and Expression Response (EEER, Workshop 3667904171).
- Amended by: [ADR 0534](0534-active-ragdolls-head-and-arms-go-through-the-modules-lead.md) (the look at whoever hit
  it goes through the module's lead) and [ADR 0535](0535-active-ragdolls-tell-the-life-layer-what-happens.md) (the
  life layer has the face), 2026-12-24.
- The instructions of 2026-12-02 from the rounds before stand: an experiment, for characters spawned while the
  switch is on, off by default, inert while off, not on the Workshop page, in the changelog or on the GitHub page
  until the user decides; and "push a passed version on your own judge".
- Package only: the Model Hotloader's Lua (`active.lua`, `active_model.lua`, `active_ui.lua`, the new
  `active_face.lua`, the seven catalogs for one new setting), the engine's module 0.6.0 (`delirium/native`, with a
  fourth change to the engine's source at build time, `pins.delirium.edits`), and the companion's render guard's
  list of the package's Lua files. EEER's own code is not changed. No loader change.
- Report: [active-ragdoll-round6-report.md](../handover/active-ragdoll-round6-report.md).

## Context

What each point was made of, found before anything was changed (the module's trials on a citizen's rig; the report
has the numbers):

1. **The straight elbows.** The fifth round gave the arms a zero pose at rest, and the engine's reactions still left
   an arm straight: the arm left out of a wound grab (a shot in the other arm or a thigh), both arms in a blow, the
   arm that points a gun. A probe of the engine's joints read that elbow's *aim* at 0 with its muscle at full
   strength: the engine's own reactions aim an arm they have nothing for straight (the balance's arms in a stagger,
   the shot's loose arm). Gravity was not it, and no weakness of the arm.
2. **The head.** In every shot reaction the head pointed 50 to 85 degrees down for the whole three seconds, whatever
   the weapon or where it hit. Two things made it. The engine's shot reaction looks at the wound and at the one who
   shot by turns, but a shot through the engine's C interface is told only where it landed: it looked at the wound
   alone, and with a hand on a wound in the chest that is down. And the engine's head looks, and several reactions,
   take a neck joint at 0 for a level head, where a carrier's bind pose holds the head level over a neck bent forward
   (a citizen's zero pose had the neck at -0.34 radians): a look at someone straight ahead came out 25 to 30 degrees
   low, and a reaction that set the neck straight held the head 19 low. Once the reaction had the torso upright again
   the head still hung.
3. **The face and the eyes.** The body that stands in for a character had what changed on its waiting NPC's face
   (the fifth round), so a hit's face came with EEER's own reaction to the hit and went with it: EEER hands a living
   face back after its reaction. Nothing of it was left while the character lingered in the engine's hands or hung in
   the physics gun, and a body with no EEER had no face of its own at all. EEER's eye tracking aimed the hidden NPC's
   eyes; the body's were the Model Hotloader's, straight ahead. EEER offers no way for another add-on to start one of
   its expressions (its trigger is local to its file); it does keep each NPC's eye target where the Model Hotloader's
   eye adapter sees it (`MMDEyeTarget`, set by its `SetEyeTarget`).

## Decision

1. **An elbow floor.** Every agent made upright has its elbows aimed no straighter than 16 degrees
   (`Engine::elbow_floor`, `REST_FLOOR`, set with the arms' rest; Lua's `ElbowFloor` changes it): after the engine's
   behaviours and holds have set an elbow's aim, the floor raises it. A hanging arm then reads 12 to 19 degrees, one
   that points a gun 16; a hit can still swing an arm past it. The engine has no such setting: the build edits its
   source (below). In the body the game's physics moves (the default since ADR 0310) the module also lets an arm's
   bodies keep the engine's own turn and spin through differences with the game's under 6 degrees and 1.5 rad/s (the
   size it already takes for a push), instead of taking the game's for any difference over 0.1 rad/s: in the PoC that
   brought the left elbow from 0 to 3 degrees to 1 to 18, a part of the way. The rest is open (Consequences).
2. **A level head.** Every agent, lying or not, has its neck and head joints recentred at the carrier's bind pose
   (`Engine::level_head`): the engine's own recentring of a joint (its playroom offers it as `recentre_joints`), at
   the turns the bind pose gives the parts, the parts left as they are, and those joints' zero is then 0. A citizen's
   level look then reads -11 degrees where it read -30, and standing it reads -3 as before. (Turning the parts to the
   bind pose for the length of the recentring woke the body and set a hosted standing body stepping a few seconds
   later in the module's test; the edit reads the turns from the pose instead. Recentring at the pose an agent is
   made in would make an NPC's turned head at the takeover its straight ahead.)
3. **A look at each hit.** A shot or a blow that leaves a character alive draws where it looks (`M.LookChoice`): at
   whoever hit it (55 in 100), away from them, a quarter turn and more to a side and a little down (20), or at the
   wound alone (25); a timid character (a citizen) turns away more (35, 40, 25). The engine is told the place as its
   attacker, unarmed (a look and no gun), before the hit's reaction starts, and again every quarter second while the
   look lasts (`lookTick`; at least five seconds, longer with a longer linger; the shooter moves, and a fresh agent
   knows nothing of it); the shot reaction's turns between the wound and the other place are drawn per hit
   (`M.LookTimes`, told as overrides of the shot's head look timers). A character pointing a gun it kept looks where
   it points, as before (active_weapon.lua). A blow's reaction looks at the place drawn. The build edits the C
   interface so that a shot's reaction knows the attacker the agent was given.
4. **A face and eyes of its own.** For as long as the engine has a body, it shows, for each expression morph, the
   larger of its NPC's weight (EEER's faces and any other add-on's or scene's, as they are) and a face of its own
   (the new `active_face.lua`): pain while it staggers, lingers and lies hurt, more for a fresh and harder hit and
   for less health; strain in the physics gun's hold and fear when carried off its feet; effort as it gets up; a
   dying face for three seconds after death, then the body is left to EEER's corpse faces. The face moves (slow
   swells, a grimace now and then, breath through the mouth, blinks) and goes as the picture goes back to the
   animation, so the NPC's own face is there when the NPC is shown. It uses the model's own morphs by the Model
   Hotloader's names for them or the standard MMD ones (`M.FACE_MORPHS`: worried and angry brows, a squint and a
   squeeze, startled eyes and small pupils, a grimace, the mouth's corners down, an open mouth); a model without one
   goes without it. Its eyes look at whoever holds it in the physics gun, at the place its hit's look is at (the
   wound itself for a look at the wound), at the one EEER's eye tracking aims its NPC at, or at a player in front of
   it, through the Model Hotloader's eye adapter as EEER aims a ragdoll's eyes. One setting,
   `mmdhl_active_ragdoll_face` (on), in the settings tab under the fingers, in the seven languages; off, the body has
   its NPC's face alone and its eyes are left as they are.
5. **The engine's source.** A fourth change at build time, said in the part's notice: five exact edits recorded in
   `pins.delirium.edits`, each with the number of places it must find (or the build stops), applied before the C
   entry points are made to unwind: the elbow floor (after the joints' holds in `nm.rs`), two C functions
   (`nm_agent_elbow_floor`, `nm_agent_recentre_from_incoming`), the recentring at a pose given (`nm.rs`, with the
   joint frame it needs in `ragdoll.rs`), and a shot's hit that carries the agent's attacker (the C interface's three
   places a shot's hit is made).

## Consequences

- A head that comes up to look at the shooter (or away, or at the wound), and a face that shows pain or strain for as
  long as the engine has a character, with EEER's faces on top, on characters spawned while the switch is on.
  Everything stays behind the switch, off by default; the face has its own setting besides.
- **The elbows are bent in the engine, not yet in the body the game's physics moves.** The PoC read the left elbow of
  that body at 0 to 3 degrees through every reaction (1 to 18 with the arms' tolerance), where the engine aimed it 16
  to 57 and where the engine placing the body (`mmdhl_active_ragdoll_drive` 0) gave 14 to 143. Ruled out: gravity
  (the hosted bodies have none), the drive's correction pace, a stronger arm hold, the joint's range on a plain
  ragdoll, the carrier's arm inertia offline. Left for a next round: how the game's ragdoll elbow takes the engine's
  bend (its axes against the engine's hinge).
- The two module tests that hung on one chaotic outcome are asked differently: the get-up test lays its bodies on
  their front and their back instead of pushing them over (the push that gave each side had changed with every
  change to how a body stands: 130 N s, 180, 260), and the physics gun's yank is asked over two distances and two
  paces each way, all but one throwing the body (one yank of 32 at 2 to 4 m kept up in this build).
- A look draws from `math.Rand`, so it differs from hit to hit and character to character; with varied reactions off
  every hit looks at the one who hit it.
- What a look asks is a place for the engine's shot and balance reactions; whether the head gets there is the
  engine's (its neck's limits and stiffness, the hand on the wound pulling the shoulders round).
- EEER's code is not changed. Its own expression presets are still its own: the body's face is built from the
  model's morphs, and EEER's faces for a hit come on top of it through the NPC.
