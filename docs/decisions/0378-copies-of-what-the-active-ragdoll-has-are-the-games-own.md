# 0378. Copies of what the active ragdoll has are the game's own

- Status: Accepted 2026-12-08, for the user's report of the same day: with the Dynamic Active Ragdoll on
  (`mmdhl_active_ragdoll`, the Model Hotloader's experiment, off by default,
  [ADR 0303](0303-active-ragdolls-with-delirium-physics.md)), the duplicator did not work. Package only
  (`packages/model-hotloader`, `mmdhl/active.lua`, `mmdhl/active_face.lua`); still withheld from the changelog, the
  README and the Workshop page.
- Builds on [ADR 0305](0305-active-ragdolls-body-shapes-and-get-up.md) (the body that stands in for a living NPC) and
  [ADR 0310](0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md) (the body the game's physics moves for the
  engine).

## Context

Reproduced in the PoC on gm_construct with the published package and GMod's Duplicator tool, used the tool gun's way
(its trace and mask, Sandbox's `CanTool`, the tool's `RightClick` and `LeftClick`, and `dupe_save`'s
`util.TableToJSON`; [dupe-workshop-folder-report.md](../handover/dupe-workshop-folder-report.md)):

- Props, a Hotloader citizen that nothing has touched and a Hotloader ragdoll copy, save and paste with the switch
  off and on.
- **The body of a hit character.** With the switch on, every hit, push or pull hands a living Hotloader NPC to the
  engine (the default), and what the player then sees and aims the tool at is a `prop_ragdoll` that stands in for it
  (`takeNPC`). That body is `DoNotDuplicate`, so that a save holds the character once, as its NPC; the duplicator's
  walk (`GetAllConstrainedEntitiesAndConstraints`) leaves such an entity out. The tool still answered the copy: a dupe
  of 0 entities, and the paste made nothing.
- **Its corpse.** When the NPC dies, the same body becomes its corpse and stayed `DoNotDuplicate`: never copied, never
  saved, though it is an ordinary ragdoll of the game's by then.
- **A body the engine has.** The duplicator saves each physics object's frozen state and gravity. The engine holds a
  placed body's bodies frozen, and the game's physics moves a driven body's bodies with gravity off
  (`active_drive.lua`). A copy of a ragdoll brought to life pasted a ragdoll that hung in the air.
- **The face module's writes.** A character the engine has, or a living one after a hit, carries the face module's
  writes for a while: morph weights (a pained face), the eyes' offsets and turns, a turned chest
  (`ManipulateBoneAngles`), an eye target. The duplicator saves them with the character, and a paste kept them for
  good (a `manipulate_bone` entity on the pasted citizen; none with the switch off).

## Decision

A copy is of the game's own character, not of what the engine does with it at that moment. While the switch is on:

- **The body that stands in for a living NPC is copied as that NPC** (`M.CopiedAs`, wrapping the duplicator's walk):
  the NPC waits under the body's hips, so the paste is the character, standing, at the body's place. The body itself
  stays `DoNotDuplicate`, and a save still holds the character once.
- **The corpse is a body of the game's**: `died` clears its `DoNotDuplicate`.
- **A body the engine has is copied loose, with the gravity it had** before the engine (`st.keep`), not frozen or
  floating as the engine holds it (`M.CleanCopy`, wrapping `duplicator.CopyEntTable` after the Model Hotloader's own
  wrapper in persistence.lua). The body itself is left as it is.
- **The face module's writes go into the copy as they were before** (`F.CopyOwn`): each morph it owns at its weight
  from before, the eyes' offsets and turns and the chest's turn as they were, the eye target the character had. What
  another writer changed since stays, as `F.Release` and `freeHead` leave it.
- Both wrappers are put in once when the file loads and do nothing while the switch is off.

## Consequences

- Copying a character mid-reaction gives the character, with the health it has; its reaction is not copied.
- A copy pastes with the shape and position the engine's body has now (a lying corpse pastes lying), its bodies loose.
- Advanced Duplicator 2 was not tested (the user does not have it installed): it walks constraints and copies entities
  its own way, so only what it takes from the entities (the corpse no longer `DoNotDuplicate`) reaches it.

## Alternatives considered

- **Drop `DoNotDuplicate` from the stand-in body**: a save, which copies every entity, would hold the character twice
  (the hidden NPC and its body) and a load would make both.
- **Copy the stand-in body as a ragdoll**: the player aimed at a living character; a paste of a ragdoll in its
  momentary pose is not what they copied.
- **Hand the NPC back before copying**: the copy would end the character's reaction in the game.
