# 0451. A hit painted later is traced in the pose it was made in

- **Status** Accepted 2026-12-21, merged on 2026-12-22 and shipped off until the user has tried it, on the user's
  "Review and merge all items" of 2026-12-21. Its limit of 16 poses a log (point 1), 1536 rows (point 3) and 128 KB a
  second (point 8) are replaced by [ADR 0453](0453-bullet-holes-before-anyone-turns-them-on.md). GitHub issue 41, after
  phase 4 ([ADR 0450](0450-bullet-holes-for-later-players-corpses-and-copies.md)), on the user's "Yes, build it" of
  2026-12-21 to the fix that record's report proposed. The user's decisions of 2026-12-20 hold: Model Hotloader
  characters only, off and not announced until the user has tried it.
- **Scope** The Model Hotloader's natives (`damage.cpp`, `damage.hpp`, `module.cpp`, `physics.cpp`, `runtime.hpp`) and
  `mmdhl/damage.lua`. No runtime or loader change, no changelog line.
- **Report** [issue41-phase4-report.md](../handover/issue41-phase4-report.md), its sections on poses and on the code review.

## Context

- A game that sees a character later paints its holes from the server's log (ADR 0450). It traced each hit from the
  carrier bone it had struck, where that bone is now. Cloth that several bones move is not where one bone says on a body
  that has moved since: after a save of a corpse, three of its six hits made holes again, four of them made while it
  stood as an NPC.
- The hole limit's repaint (ADR 0448) traced the kept holes again too, with the same fault on a body that had moved.
- The server knows a carrier's bones, not the hair and clothing the natives' physics moves on each game.

## Decision

1. **The log keeps the pose of each hit**: the place and turn of every bone the server has set up beside the carrier's
   root, and which way was up. A body that has not moved (three quarters of a unit and four degrees a bone) shares its
   last hit's pose; a log goes out, and into copies and saves, with its newest 16 poses, about 13 bytes a bone. Copies
   made without poses are still read.
2. **The natives trace such a hit on the character as it stood then**, placed by its root now: the model is evaluated on
   the kept carrier pose (`evaluatePose`, so bones that take over another's turn follow too) and the vertices of the
   chunks near the shot are skinned to it (`skinPosition`, every skinning type). Masks are in texture space, so the hole
   is then where it was on the cloth, whatever the body does. The hole's ragged edge begins at a direction of the body's
   root, not of the world's, so it lies on the cloth the same way however the body has turned.
3. **The game that paints a hit as it happens gives its word on it** (`Earlier::Word`): the shot; how far along it the
   first drawn surface lay and the cut began, and in which part, or that it cut nothing, or met nothing; the rule of what
   tears it went by; how far its hole reached; and the model's bones that move the hole's triangles, the strongest 124,
   beside the carrier root's bone. That holds the cloth's shape, which the server never sees, and the pose that game drew,
   which an animation puts a moment off the server's. Each game keeps it for its own repaints. The host's game tells its
   server, which adds it to the hit, so logs, copies and saves carry it (up to 1536 rows of 16 bytes a log, the newest
   hits first). The server takes no other player's word, nor a second one.
4. **A later trace goes by that word.** The shot and those bones are put where they were, and the triangles on every other
   physics bone left out: the shot did not cut them. The cut begins where that game found it. It is not looked for again:
   the word's numbers are rounded (a hundredth of a unit), and a line that met the rim of a skirt or a fold then can pass
   it by less than that now. A game that lets other parts tear than the one that painted looks for the cut itself. For
   that game, for a hole larger or deeper than the one painted, and for a hole over more bones than the list holds, a bone
   that is not named is not known to be out of the way: it takes point 5's shape.
5. **Without a word** (a dedicated server; a hit nobody painted), hair and clothing the physics moves take the shape
   they have now, or at rest where that hung under a gravity clearly nearer to the hit's, in the frame of the bone they
   hang from (.03 in the cosine): a skirt shot on a standing NPC hangs again for the shot, though its corpse lies down.
   What the posed shot meets decides: bare skin then makes no hole now. Only a posed shot that meets nothing, or a hit
   without a pose, is traced on the pose drawn now.
6. **A shot on the pose drawn now starts from its bone as that pose has it**, a hit as it happens too. The game's own bones
   are ahead of it, for one that moves by some frames and for one out of view, posed ten times a second, by up to .2 s: on
   a character moving at up to 180 units a second such shots landed 2-2.6 units beside and 6 of 45 met nothing, and with
   point 3 that miss would have been everyone's.
7. **The hole limit no longer traces anything**: each shot remembers the texels it asked for, and the kept ones are put
   into new masks as they were painted. A part whose new mask the runtime refuses keeps the one it has.
8. **Hits travel to every game that has the character**, not only to players who see the point that was hit; a clear goes
   to everyone. Logs go to a player one after another at 128 KB a second. A body that stands in for a character (the
   Dynamic Active Ragdoll) and the character it gives back share their logs, as an NPC and its corpse do.
9. **A frame paints at most 4 ms of the hits that happen in it** (an explosion beside a crowd sends dozens), the rest in the
   next frames, before any log's. A hit for a character still loading is left to its log; phase 3's queue of five seconds
   is gone.

## Alternatives

- **The guess of point 5 for every hit**, the first build of this: in the PoC, of ten holes on a corpse shot while it stood
  seven came back, the three in its skirt did not, and the ones on the chest had other shapes.
- **The bones the hair and clothing physics moves alone** in the word, not the shot nor the others: seven of seven holes
  came back, with .85-.99 of their texels in common.
- **Looking for the cut again** along the shot of the word: of 4,477 holes in the swinging clothing of the character the
  add-on comes with, 37 came back elsewhere or not at all and 110 with less than .95 of their texels in common; by the
  depth the word gives, none was missing and five were under .95 (.915 at worst).
- **Finer numbers in the word**: a smaller slip is a rarer one, and the range left for a bone far from the hips smaller.
- **Every player's game reporting to the server**: one player's word would go into what the others see.
- **The painted texels in the log** instead of the bones: exact, but up to 100 KB for one hole.
- **Each bone moved by its carrier bone's change, the rest by their parent's**: wrong for legs and sleeves whose bones
  take over another bone's turn without hanging from it, as most MMD models' do.

## Consequences

- In the PoC every hole of a corpse and a ragdoll came back in 90 repaints (holes off and on, laid down, turned, from a
  save), in the same parts, with .97-1.00 of its texels in common, mean .997; a repaint takes 2.5-3.4 ms on average, spread
  at 2 ms a frame.
- On a dedicated server a player who joins gets the guess of point 5 for cloth the physics moves: a hole there can be off,
  or missing, for that player.
- The natives keep each shot's texels, some 8 bytes each (at most 24 MB a character, then the oldest are forgotten).
- What the painting game's screen settings made of the hit is only partly everyone's: each game keeps its own hole size,
  edge and choice of parts, and finds the cut itself when its choice of parts differs.
