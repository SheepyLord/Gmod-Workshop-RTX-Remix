# active_face.lua

A hit can produce a wince, a gasp, gritted teeth or a shout, followed by lowered mouth corners and a worried brow. `F.RememberFocus` carries the attacker target across repeated shots and an NPC handback. Quiet characters can blink and glance toward a nearby player. The face writer protects discrete squeeze, tear and crying morphs during blends.

The face and the eyes of a body the Dynamic Active Ragdoll's engine moves
([ADR 0330](../../../../../docs/decisions/0330-active-ragdolls-bent-elbows-a-level-head-a-look-and-a-face-of-its-own.md)):
on by default since ADR 0578. The server's alone: [active.lua](active.lua.md) includes it past its client part and calls
it for each body it drives, every tick, from its `face` (with the setting `mmdhl_active_ragdoll_face`, on by default
while the feature is on, the body's own face and eyes; off, the NPC's face alone). It is never sent to a client.

A living character's waiting NPC is the one the game, its scenes and other add-ons give expressions to (Enhanced Entity
Animation and Expression Response, EEER, among them: the pain of a hit), and the body that stands in for it is the one
that is seen. Until the sixth round the body had only what changed on the NPC's face, so a hit's face came and went
with EEER's own reaction, and nothing was left of it while the character lingered or hung in the physics gun (the
user's report of 2026-12-03). Now the body has the NPC's face and, on top of it, a face of its own for as long as the
engine has it: its mood and strength from active_model.lua's `M.FaceMood` (pain while it staggers, lingers and lies
hurt, more for a fresh and harder hit and for less health left; strain in the physics gun's hold, fear when carried off
its feet; effort while it gets up; a dying face), and the weights from `M.FaceTargets` (slow swells, a grimace now and
then, breath through the mouth, blinks), on the model's own expression morphs (`M.FACE_MORPHS`: by the Model
Hotloader's names for them, which come from SCMI's table, or the standard MMD ones). A model without such a morph goes
without it. EEER's code is not changed and not needed.

**The package's life layer comes first.** Where `mmdhl.life` has a character (`A.Theirs` in
[active_acts.lua](active_acts.lua.md)), its face, lids and eyes are that layer's to draw and `active.lua` does not call this
file for it at all: two writers on one face is what no face survives. It is told what happens instead. Without the layer,
or while it is off, everything below is as it was.

## What it has

- **`F.Tick(st, now, mood, p, fade)`**: one tick of a body's face, `M.FACE_EVERY` seconds apart at most. For each
  morph the body shows the larger of the NPC's weight as it is (for a body with no NPC, the face it had when the engine
  took it) and its own, which goes to what its mood asks at `M.FACE_EASE` and to nothing when there is no mood. `fade`
  is how much of its own face shows: active.lua lowers it while the picture goes back to the animation, so that the
  NPC's own face is there when the NPC is shown again. A morph is written when it changes by more than
  `M.FACE_CHANGE`, and when its own part of it has just gone.
- **`F.Eyes(st, now, at)`**: the body's eyes on `at` (a place in the world; nil, straight ahead), every
  `M.EYES_EVERY` seconds, through its eyes attachment as Source and EEER aim a ragdoll's eyes (`SetEyeTarget` with the
  place in the attachment's frame; the Model Hotloader's eye adapter in native_tools.lua turns a carrier's eye bones).
  active.lua picks the place: whoever holds the body in the physics gun, the place its hit's look is at (the wound
  itself for a look at the wound), the one EEER's eye tracking aims its NPC at (`MMDEyeTarget`), or `F.Someone`.
- **`F.Someone(st)`**: the eyes of the nearest living player within `M.EYE_RANGE` units whose eyes are within the cone
  of `M.EYE_COS` of where the body's face points; nil when there is none.
- **`F.KeysOf(rag)`**: the model's morph for each key of `M.FACE_MORPHS`, by the rig (cached; nil for a model that has
  none of them).
- **`F.CopyOwn(ent, data, records)`** ([ADR 0378](../../../../../docs/decisions/0378-copies-of-what-the-active-ragdoll-has-are-the-games-own.md)):
  a copy of a character by the duplicator or a save (`data`, the table `duplicator.CopyEntTable` made) as it is
  without this module. For each record that names `ent` (a body's state, a living character's face and eyes), the
  morphs it owns go into the copy's native state at their weight from before, its eye offsets and turns and the turned
  chest into the copy's bone turns as they were, and its eye target back to the one the character had. What another
  writer changed since stays as it is now; the entity itself is not touched. active.lua calls it for every copy while
  the switch is on.

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(scenario `round6`: a pained face over the NPC's, the eyes on the shooter, the setting off, a dying face).

## Burst timing without a second writer

When the Active Ragdoll controller owns a character, its hit expression uses the shared
`mmdhl_life_hit_refresh` and `mmdhl_life_hit_extend` settings if present. The hold is
measured from the first expression and a different forced style starts a new one. Without
these settings the previous timing applies. The optional local trace distinguishes a new
selection from reinforcement of the current expression.

The controller still yields to Life for imported characters it owns. The old writer
cannot measure PMX vertices, so it continues to leave discrete artwork and full-face
emotes to existing animations and manual poses.

The server writer uses a separate sequence for the style and pace of each hit.
Dynamic avoids the last style when the current rig has another usable expression.
A forced style still wins. On a rig with only an open mouth, a clench or wince
uses a smaller opening. Interrupting a held expression blends the previous
weights into the new one over 140 milliseconds. A Face Poser snapshot releases
the writer. None of these choices changes the host's repeat or extension limits.
