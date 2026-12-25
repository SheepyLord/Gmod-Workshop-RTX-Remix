# 0536. A changed expression uploads what it moves, and a hole leaves the character on the fast path

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The Model Hotloader's natives (`skin_stream.*`, `model.cpp`, `renderer.cpp`). Package only, no runtime
  change. Extends [0519](0519-a-characters-vertices-are-made-where-they-are-drawn.md) and amends its decision 6:
  characters with bullet holes no longer take the way before.

## Context

- Under RTX Remix a character's vertices are skinned where they are drawn (0519). A changed expression marked every
  block of them as changed, so a blink wrote the whole character again and had all its acceleration structures
  refitted.
- A character with bullet holes left that path altogether: every vertex was made on the processor in every frame, and
  every part was a draw of its own.
- With holes on by default ([0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md)), and with faces
  that move all the time ([0537](0537-the-life-of-a-character-is-made-in-the-natives.md)), both would be everybody's
  case.

## Decision

1. **The blocks an expression moves carry the change**, in pages of 32: those it moves now and those it moved before.
   A draw's runs end at page boundaries, and one locked range is written for each draw: from its first to its last
   changed run, or the whole draw when that is more than three quarters of it.
2. **Setting an expression evaluates the skeleton only when a bone expression changed.**
3. **The intact triangles of a torn part stay a streamed draw.** Behind it come up to three small ones from the same
   bone matrices: the torn rim with the damage mask, the skin beneath, the dark of the hole.
4. **Whoever needs the vertices themselves** (a shot, the hole editor) gets a copy made beside the snapshot
   (`Instance::readVertices`), over the workers, in memory that is used again and let go after 600 frames without a
   reader; asking no longer ends the streaming.

## Consequences

- Uploaded a frame (middle values of 19 characters, outside the game): a blink of a character that otherwise stands
  still 0.16 MB, an opening mouth 0.14, where the whole character was 2.5 MB.
- In the game a standing character with eight holes uploads 3.09 MB a frame, 3.08 without them, 4.90 before.
- Buffers written in part equal buffers written whole, byte for byte; a reviewer's own program found the same over
  4,875 uploads on each of three characters.
- No frame times were taken; that needs a quiet computer.
