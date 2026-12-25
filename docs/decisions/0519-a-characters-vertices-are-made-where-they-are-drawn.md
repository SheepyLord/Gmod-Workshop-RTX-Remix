# 0519. Under RTX Remix a character's vertices are made where they are drawn, and parts that look alike are one draw

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Amended by** [0536](0536-a-changed-expression-uploads-what-it-moves.md): characters with bullet holes no longer
  take the way before (decision 6), and an expression uploads what it moves (2026-12-24).
- **Scope** The Model Hotloader's natives and `mmdhl/native_render.lua`; one line of behaviour in the companion's
  `nativeloader_imported_normals.lua`. Package only, no runtime change.
- **Extends** [0467](0467-character-loading-and-drawing.md).

## Context

- In every frame the main thread deformed every vertex of a character into a snapshot of 64-byte vertices, shared between
  30 threads, and waited for the last of them. The render thread then copied the vertices of each part into one of three
  buffers and drew each part alone, 63 to 83 draws for one character.
- Beside a busy program one of the 30 threads is always pushed aside, and the frame waits for it. Every draw costs the
  renderer a copy, an instance and several records.

## Decision

1. **Under RTX Remix a snapshot holds what the vertices are made from** (the bone matrices, the vertices an expression has
   moved, those of SDEF and QDEF) and no vertices. The main thread makes that and the exact bounds. The render thread
   skins each draw's own vertices straight into the locked buffer: once, in ascending order, with ordinary stores, never
   read back.
2. **Parts whose materials give a draw the same state** (shader, every variable, texture, colour, opacity) **are one
   draw** of at most 65,535 vertices and 50,000 triangles, the most Remix puts into the structure meshes share
   (`rtx.maxPrimsInMergedBLAS`). Blended, additive and ignore-depth parts, and parts whose triangles an expression
   changes, stay alone and in their order.
3. **A part shares a draw until an expression or a tool first shows, hides or tints it;** from then on it shares only with
   parts that always change with it (`Model::looks`: their colour in the file and what each material morph does to them).
   To Remix a draw with another list of triangles is another mesh, without the positions of the frame before. So a part
   that appears never touches a draw that is there, and one that was visible (a jacket) leaves its shared draw once and
   never joins it again. What the file hides at rest (hearts, tears, other clothes) stays apart from the start. The
   character remembers it for its life, and its model hands it to the next character, so for most even that once does not
   happen.
4. **The merged materials take turns being bound**, so whatever follows a character's materials by name still sees each of
   them. The one about to be bound is compared in full with the first of its draw every frame, and eight others in turn. A
   material that an add-on has changed never shows on other parts, and its own part shows it within a few frames.
5. **The triangles of an alpha-tested texture that can have a hole at no size of that texture are a draw of their own**
   (`neverCut`, down to eight texels): the renderer can trace it as opaque and refit it when it moves
   ([0523](0523-moving-characters-keep-their-history-and-micromaps-are-sized-per-triangle.md)). Both draws keep the alpha
   test, so a wrong mark could cost speed but not the picture. For sizes that are powers of two all levels are folded into
   one mask of the finest, so that a triangle is looked at once.
6. **The way before stays** for everything that needs every vertex or did not look the same: starts without RTX,
   processors without AVX2, soft bodies, characters with bullet holes, physical fingers, edge and shadow passes, materials
   with another vertex layout, tools, and characters with a colour one sees through. While "Recalculate normals for RTX"
   is on, parts are not merged: Remix averages normals within a draw, and layers that lie on each other would cancel out.
7. **A frame's shared work uses at most eight lanes** (all with four processors or fewer), and the workers are one step
   above normal priority only while a frame waits. Physics ticks, which no frame waits for, run at normal priority, not
   below: such a thread takes locks the frame takes too.
8. **The parser's copy of a character goes once it is loaded**, a heap object for each vertex and each offset of an
   expression; the offsets are kept in arrays. Not for a model with soft bodies, whose physics is made from that copy.
9. **A character's physics world starts with room for 256 pairs of near bodies** instead of 4,096; Bullet takes the rest
   from the heap. Of 178 characters half have fewer than 768 pairs, one in ten more than 2,219, a few more than 4,096.
10. **The check before a call through an engine interface**
    ([0234](0234-what-a-server-a-workshop-item-and-lua-may-reach.md)) asks Windows about pages (`QueryWorkingSetEx`), not
    about regions (`VirtualQuery`, which walks a library's whole code), and remembers nothing.
11. **A job of the shared pool of workers comes from the runtime only.** The physical fingers' map reader
    ([0419](0419-physical-fingers-for-hotloader-ragdolls.md), off by default) had its code in the client module; a player
    who left the map while it waited or ran had a worker run code that was gone. `jobs.hpp` says so for the next one.
12. **Expression weights go to the natives as the list of numbers they are** (`SetMorphWeights`), not as text, and the
    scene capture gives its report as text only when it is asked for.

`mmdhl_streamed_skinning 0` and `mmdhl_merged_parts 0`, two client variables that are not saved, bring the way before back
in a running game.

## Consequences

- **Frames.** In every one of these sessions other programs used 96 to 99 % of the processor, so the numbers compare the
  old and the new way inside one launch and nothing else:

  | Session | Scene | Old way, ms a frame | New way |
  |---|---|---|---|
  | `hlnative-all`, 1920x1080, the round's first renderer | four characters | 11.66, 12.84 | 9.03, 9.81 |
  | `hlnative-final`, 1920x1080, a later renderer | four characters | 8.28, 11.02 | 7.26, 10.32 |
  | the same | one character | 8.18 | 8.11, 7.99 |
  | `hlnative-last`, 3840x2160, the card alone | one character | 14.76, 14.78, 15.18 | 14.91, 14.61, 14.46 |

  With one character, and where the graphics card sets the frame, there is no difference.
- **Draws:** 27 instead of 68 for one character, 68 instead of 193 for four. A character that holds still uploads nothing.
- **Memory in the natives** (four copies at once, outside the game): a 131,000-vertex character 56 instead of about 137
  MB, a 24,000-vertex one 14 instead of 39 MB.
- **The same picture:** the way before equals the released natives byte for byte in 7,600 poses of 19 characters, and the
  new way equals the way before in every vertex of every draw. Pictures of a held pose differ no more between the ways
  than two pictures of one way do. The motion of 59 characters over 90 physics steps is the same bit for bit.
- The first time a visible piece of clothing is taken off, the draw it shared is a new mesh for the renderer, once for
  each model in a game. Photographed one to three frames later it shows no more than the change itself does.
- No package and no documented workflow uses geometry replacements for imported characters (their hashes change with every
  pose); such a replacement would not match a part that is drawn with others.
- Not run in a game in this round: a start without RTX, the x86-64 beta's engine, VR, a server with several players, an
  AMD card or one with 8 GB.

## Alternatives considered

- **Only parts that no expression can ever part share a draw:** 416 draws over 19 characters instead of 283, because many
  files have a switch for nearly every piece of clothing; one character then cost the render thread more than the way
  before.
- **Helper threads for the render thread's part:** slower, 10.48 ms a frame against 9.03 and 9.81 with four characters.
- **Non-temporal stores into the locked buffer:** slower once the renderer's reading is counted.
- **Keeping Windows' answer about a library's pages for a tick of the clock:** every second or third frame still paid for
  it.
