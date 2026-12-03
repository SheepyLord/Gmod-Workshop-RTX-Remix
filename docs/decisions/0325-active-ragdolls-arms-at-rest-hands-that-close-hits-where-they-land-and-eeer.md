# 0325: Active ragdolls: arms at rest, hands that close, hits where they land, a quieter ground, and EEER beside them

- Status: Accepted 2026-12-03. The user's report of 2026-12-03 on the fix after the fourth round
  ([ADR 0321](0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md)): "Very
  good, your work is very well. We just need a few more fine tuning to resolve minor bugs and inconsistencies.
  1. The arm and hand's motion looks very unnatural, arms always trying to keep straight without doing any animation.
  2. The finger's motion is also a bit off, the palm is always open, no gripping or so.
  3. The character feels to weak and quite easy to lose balance.
  4. The damage taking of the character in physical stats is incorrect (too less).
  5. The ragdoll can struggle to hard on the ground and keeps rolling."
  And: "Additionally, https://steamcommunity.com/sharedfiles/filedetails/?id=3667904171 should be applied to the
  character and character in Delirium driven state, you are allowed to edit the code of that workshop item directly
  to make it adapt (it is a vanilla addon)." That item is the user's own add-on, Enhanced Entity Animation and
  Expression Response (EEER).
- The instructions of 2026-12-02 from the rounds before stand: an experiment, for characters spawned while the
  switch is on, off by default, inert while off, not on the Workshop page, in the changelog or on the GitHub page
  until the user decides; and "push a passed version on your own judge".
- Package only: the Model Hotloader's Lua (`active.lua`, `active_model.lua`, `active_weapon.lua`, the new
  `active_eeer.lua`), the engine's module 0.5.0 (`delirium/native`, with a third change to the engine's source at
  build time, `pins.delirium.zero`), and the companion's render guard's list of the package's Lua files. EEER's own
  code is not changed. No loader change, no new setting.
- Report: [active-ragdoll-round5-report.md](../handover/active-ragdoll-round5-report.md).

## Context

What each point was made of, found before anything was changed (the report has the measurements):

1. **The arms.** The engine brings every joint its behaviours do nothing else with back to its *zero pose*
   (`Effector::blend_to_zero`; its body balance blends the whole upper body there every step). It takes the zero
   pose from the pose its agent is made in, which is the fit's: the carrier's bind pose. A Model Hotloader carrier's
   bind pose is an A-pose: standing on the engine's balance, a citizen held its upper arms 41 degrees out from its
   sides with its elbows straight, whatever its animation had had. The engine's own arm reactions (the arms
   windmilling, the arms out to a push) were on for a character only by chance, a half and a third of the time.
2. **The fingers.** A relaxed hand was at 0.7 of a hand's resting curl, and every hit spread both hands for half a
   second; a limp hand was at 0.8. Only a held weapon closed a hand.
3. **The balance.** The engine on its own is sturdy: a citizen's body on its balance came through a 110 N s push from
   behind (2.3 m/s) and a pistol shot at any health the module gives, at every strength from 100 % to 200 %; 140 N s
   took it down only with the game's step limit. What took characters off their feet in the game was ours: a hit
   weakened the limb *nearest the place it landed* (a thigh for a shot in the belly, an arm for one in the chest by
   the arm that hung there), by up to half a limb's strength a hit, and two such hits in a leg kept a character down
   for good.
4. **The damage.** A shot on a body that stands in for a living NPC is passed to the NPC after the game's hook
   `ScaleNPCDamage`, by the hit group of the body part nearest the hit. The base gamemode's hook gives a limb a
   quarter of a hit, and a collarbone was a limb: a shot in the upper chest or the shoulder did a quarter of what it
   did to the NPC itself. And a body thrown against a wall or dropped was hurt only from 580 units a second (a
   player's own fall hurts from 526) and a crate's hit by the fourth round's softened energy.
5. **The ground.** A hurt character on the ground ran the engine's `injuredOnGround` for its whole time there and at
   every stir: from its first second it rolls the body over and back every 3.5 seconds and kicks the legs, and its
   roll's strength only halves over eight seconds.
6. **EEER.** It gives living NPCs faces, eyes and leans of their own, and the ragdolls the game makes of them death
   faces, grips and motion. A character the engine moves waits hidden, so EEER's faces for its hits went to an NPC
   nobody saw (the body that stands in for it had the NPC's face at the takeover and nothing after). A corpse the
   engine moved as it died was told to add-ons (`CreateEntityRagdoll`), so EEER took it for its own: its death
   stiffness, its activity's continuation, twitches, masses and damping, a velocity clamp and a collision filter
   acted on the body in every physics step the engine moved it. EEER calls no hook another add-on could answer, but
   its functions are globals its own code calls by name.

## Decision

1. **Arms at rest.** Every agent made upright is given a zero pose for its arms built from its carrier's own bind
   pose: each upper arm hanging 11 degrees out and 9 ahead, the elbow bent 32 degrees forward, the collarbone and the
   hand as the bind pose has them (`Engine::rest_arms`, `REST_OUT`, `REST_AHEAD`, `REST_ELBOW`; the module's spawn
   and renew). Gravity takes some of it: standing, a body holds its arms 8 to 10 degrees out with the elbows bent 15
   to 18. The engine has no way to set a zero pose, so the build puts two functions into its C interface
   (`nm_agent_zero_angles`, which reads and sets the angles, and `nm_agent_zero_from_incoming`, which takes them
   from a pose the agent is given, as the engine itself reads such a pose), its third change to the engine's
   source, recorded as `pins.delirium.zero` and said in the part's notice; the module's Lua table reads and sets it
   too (`Zero`, `RestArms`), for trials. An agent made lying (one about to get up,
   or stirring where it lies) keeps the bind pose's until a fresh agent stands: given the rest as it lay, its get-up
   began by drawing its arms there. The arms windmilling and the arms out to a push are now on for three characters
   in four (`M.REACTION_CHANCE`).
2. **Hands that close.** A relaxed hand is the hand's resting curl itself, a limp one a little more; a new state,
   *tense*, a loose fist, is the hands of a character that was hit in the last 2.5 seconds, staggers, is carried by
   the physics gun or lies hurt (`M.HAND.tense`, `M.HAND_TENSE`). A hand is open only where it meets the ground (a
   fall broken, a get-up).
3. **Where a hit lands.** A shot or a blow on a body is put in the body part its line meets: a short trace along the
   hit's direction through the place it landed, against that body alone (`hitBody`, `M.HIT_TRACE`); the nearest part
   only where there is no line or it meets none; the hit that takes a character over, which lands on the NPC, is
   traced through the body that stands in for it in the NPC's pose. That part names the limb a hit weakens, and its hit group is the
   one the model's own hitboxes give its bone, as a shot on the NPC itself would have it, generic for a model with
   none (as the NPC's own box is); where the hitboxes give that bone none, the part's own (`M.HitGroup`: a collarbone
   is the chest). A hit weakens a limb by 1.5 times the share of health it took, at most 0.35 a hit
   (`M.INJURY_PER`, `M.INJURY_STEP`): a citizen keeps its leg after one pistol shot there and loses it after two.
   The muscles' strength is left as it was: it changed nothing measurable.
4. **What a meeting costs.** A body is hurt by the ground or a wall from 460 units a second and killed at 860
   (`M.FALL_SPEED`, `M.FALL_FATAL`); a thing that hits it costs a point of health for every 25 joules past the first
   40 (`M.IMPACT_JOULES`): a 30 kg crate at 300 units a second 20 points (the game's own table for what hits an NPC
   has 10 at 300 and 50 at 350), a melon at 600 36, a crate pushed at 100 nothing.
5. **A quieter ground.** A hurt character on the ground stirs for 0.95 seconds at a time, before the engine's first
   roll: `injuredOnGround` curls it round its wound with a hand on it and turns its head to who did it. Then the
   behaviour and the legs' kicking are stopped and the body lies still in the pose it has, 70 % relaxed (the
   engine's `bodyRelax` holding the pose), for 3 to 6 seconds, until the next stir (`M.STIR`, `M.StirGap`,
   `M.LIE_RELAX`).
6. **The face of a waiting NPC on its body.** What changes on a waiting NPC's face (its morphs, as the Hotloader has
   them) is put on its body's, at most 20 times a second, a change of more than 0.002 (`face`, `M.FACE_EVERY`,
   `M.FACE_CHANGE`): EEER's pain for a hit, and any other add-on's or scene's face.
7. **Beside EEER** (`active_eeer.lua`, only where EEER is, and only while the switch is on): its functions that start
   its support for a ragdoll (`RPE_RegisterSpawnedRagdollSupport`, `RPE_ApplyRagdollPhysTable`,
   `RPE_StartDeathStiffController`, `RPE_RegisterRagdollCollisionFilter`), its wound grab and its velocity clamp's
   hook are wrapped, and do nothing for a body the engine moves (`M.EngineHas`); EEER's own check every half second
   gives the body its support once the engine has let it go, as it gives any corpse of its. A corpse the engine
   moves as it dies gets EEER's own marks that its death motion, its activity's continuation and its stiffness are
   done, before add-ons are told of it: the engine's dying was that. EEER's own functions are back when the switch
   goes off.

## Alternatives

- **Edit EEER's code**, as the user allowed: a flag of its own for a body another system moves. Not needed: every
  place the body had to be kept from is a global function or a named hook, and wrapping them works with the copy
  every player has. A change to EEER would have to be published to its own item, which this project does not
  publish, and players with an older copy would have had none of it.
- **Ship EEER in the package**: it would run for every player of the package, switch or no switch, which the
  feature's rules forbid; and it is a separate item of the user's.
- **Arms from an animation** (the engine's `follow` with an incoming pose each tick): it pulls the arms toward the
  pose after the engine's behaviours have set them, so every arm reaction (the windmill, a hand on the wound, a
  brace) is weakened by as much. The zero pose is what those behaviours themselves fall back to.
- **A natural fit pose** (the carrier's arms bent before the engine's body is fitted to it): the fit takes its joint
  axes from where the joints are, and the first rounds found that the fit needs the arms hanging.
- **Stronger muscles** for point 3: 100 % to 200 % changed no outcome offline; the falls had other causes.

## Consequences

- A character stands with its arms by its sides, slightly bent, swings them when it is pushed and keeps its own
  arm reactions; its hands close when it is hit and stay half closed while it staggers or lies hurt.
- A shot does to a body what it does to the NPC, by where it lands, and the limb it weakens is the one it met; legs
  give way after two shots, not after one shot in the belly.
- A hurt body on the ground no longer rolls about: it lies, stirs briefly, and lies still again.
- Beside EEER, its pain shows on the body that is seen, and its corpse support starts once the engine is done with
  the body. Without EEER nothing of it runs.
- The module's record changes (a rebuilt module, version 0.5.0, with the third change to the engine's source); the
  game must be started once more after the update before the switch is used, as after every module update.
