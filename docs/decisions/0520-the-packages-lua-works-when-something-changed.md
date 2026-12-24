# 0520. The package's Lua does its work when something changed, and says nothing changed only when it knows

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** The companion's Lua (render guard, effect categories, sky, toolgun screen, blood, eye whites, the labels of
  spawned RTX lights), the RTX fixes' Lua (draw fix, light helpers, pending categories, map markers, chrome materials, map
  interface, render core), the glass add-on's debris, the bodygroup tool's hidden parts. Package only.
- **Extends** [0466](0466-bounded-lua-work-on-busy-maps.md) and
  [0511](0511-the-render-guard-looks-a-drawing-calls-caller-up-once.md); keeps what the render guard refuses and lets
  through. Replaces the one mesh of up to 24,000 vertices of [0079](0079-glass-pile-consolidation.md).

## Context

- The client's Lua of the RTX package made 214 KB of garbage in each frame of an empty scene, 245 KB with four characters
  and 579 KB with the spawn menu open (session `lua-base1`). Nearly all of it came from a few places that run for every
  draw or every frame: the render guard's search for a drawing call's caller (`debug.getinfo`, a table of 448 bytes a
  call), its record for every callback, the fixes' draw fix around every entity, the light helpers, the sky's option
  texts, the map markers.
- Several loops asked every material, entity or request in every frame or every second whether something had changed.
- The render core forced a step of Lua's collector in every frame, so that one collection followed the other. Each ends
  with a step that cannot be divided and lands in one frame.
- The first blood of a map loaded each pattern's two materials and its texture at the first landing of a drop, in the
  middle of a frame: 34 frames held up by 12 to 25 ms. A pile of 440 pieces of broken glass was one mesh whose upload held
  a frame up for 12 ms, and every piece that came to rest later had the whole pile built again.
- What the screen shows of a spawned RTX light in view (its shape, direction, cone and three or four texts) was drawn line
  by line, 700 to 800 draws a frame for three or four lights.

## Decision

1. **A drawing call's caller** is found with `setfenv(level, getfenv(level))`, which answers the function at a stack level
   without making anything; `getinfo` answers for native callers. The guard's switch is read when it changes, not at each
   call.
2. **Records of callbacks are used again.** Nothing names the record of a callback that ends in order. One that ends out
   of order (it waited in a coroutine) begins a new age: no record of an earlier one is used again, and no walk along the
   callers goes farther than 64 steps.
3. **A loop rests on what says that something changed:** the texture tracker's revision, a setter the guard sees, a
   networked count. "Not known" (no revision, an error, a material without a name, a count of 0 from another version of a
   tool) means the work of before, never "nothing changed". A slow look (5 to 20 seconds) stays under each.
4. **A look at everything is spread** over the frames of a second where nothing needs the answer at once (chrome
   materials, hidden body parts).
5. **A Lua collection begins when the heap has grown by 15 %**, at least 8 and at most 32 MB, since the last one ended,
   and is then stepped to its end.
6. **What a frame draws the same way is made once:** how the toolgun's screen is cut, which belongs to the model, the
   markers' matrix, the sky's option texts. The screen goes to the game as one mesh with the original triangles in their
   order. (As 72 polygons, tried in between, it moved some sixty pixels at their edges.)
7. **Lists of all faces, leafs and displacements of a map** are let go of after 30 seconds without a question and read
   again for the next one.
8. **First uses are prepared where the player does not feel them.** Making a material or a render target waits for the
   game's render thread, so it belongs at the end of a frame, where the game waits anyway. Loading a texture and copying a
   mesh are work wherever they stand, so they are done ahead or in parts, one a frame. An impact knows the patterns of its
   drops when it is made: they are loaded while the drops still fly, and a drop that lands on the world before that leaves
   its stain some frames later. The drops of one colour share one material.
9. **A pile of broken glass is several meshes of at most 4,000 vertices, one upload a frame.** A rebuild takes the pieces
   that no mesh has yet and the smallest meshes that fit in with them; the others stay.
10. **The labels of spawned RTX lights are drawn as one mesh of quads and five draws for a text.** A thick line was
    fourteen lines a pixel apart, an outlined text ten draws. The quads have the same width and strength and lie where the
    lines lay; circles come from a table.

## Consequences

- **Garbage a frame:** 8 KB in the empty scene, 19 with four characters, 25 with the spawn menu open (`lua-w3`). About
  half of what is left in the empty scene is the game's own.
- **One call with the render guard on**, before and now, in nanoseconds (two sessions, the second on a slower machine): a
  hook that runs while the game draws 1,756 and 565, `surface.SetMaterial` 440 and 307, `surface.DrawTexturedRectUV` 267
  and 132, `render.SetMaterial` 352 and 241.
- **The collector's last step is as long as before, only rarer:** 6 or 7 collections in a session instead of 121. Between
  two of them the heap is up to 32 MB larger than after one.
- **The toolgun's screen** took 843 microseconds of a frame and 273 as polygons. The part that is one mesh now, drawn by a
  probe in the same session, took 92 instead of the 193 of the polygons (`lua-w4`); the finished one was looked at in the
  game (`tool1`), not timed.
- **The labels of ten spawned RTX lights**, old and new in turn in one launch: 3.1 and 3.5 ms of a frame before, 0.9 and
  1.1 now (`lua-w9`), garbage 406 and 76 KB a frame (`lua-w8`). They are not the same pixel by pixel: lines, joints, texts
  and places match, and averaged over 3 x 3 pixels the two are 5.9 steps of 255 apart on the pixels they draw.
- **The first blood on a map**, twenty hits in three seconds with the old and the new code in one launch, on a busy
  computer: 3 frames instead of 13 were 15 ms or more over the middle, the longest took 38.8 ms instead of 51.5, and 2
  particle materials were made instead of 51. The patterns load one after the other now: 260 materials used for the first
  time at the end of frames took 1.1 to 1.8 ms each in the middle on a calmer computer and 10 to 48 at worst, some 11 on a
  busy one.
- A change nobody reports (another module that writes a material behind Lua's back) is seen after up to 20 seconds instead
  of 2.
- **The same answers and calls:** the render guard over 1,060 random programs and 1.8 million lines, the sky's options
  over 1,164,705 lines, the draw fix over 1,564,627 native calls, all as in the released package. The toolgun's screen
  differs from the original in at most 18 of 138,000 pixels, by 1 of 255.
- **A pile of broken glass:** 12 ms for one upload of 440 pieces before, on a busy computer, and again at every piece that
  came to rest later; 1.1 ms for the longest of six uploads of 635 pieces now, on a calmer one, each built once. By the
  number of vertices alone an upload is a quarter. A pile of 440 pieces is five draws instead of one, one of 2,000
  nineteen instead of four.
- **Not done:** loading fewer materials at the map's start (649 of 1,251 are loaded only to be left alone), which would
  trade 0.7 s of loading for a hitch at the first use of an effect; drawing the light helpers less often without the
  runtime's help, because a light would be missing ([0144](0144-the-light-updater-draws-what-the-runtime-needs.md)).
