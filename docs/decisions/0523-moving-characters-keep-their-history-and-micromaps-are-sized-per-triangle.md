# 0523. Moving characters keep their history, and opacity micromaps are sized per triangle

- **Status** Accepted 2026-12-23, in the performance round "turbo", with the user's word on small differences (below).
- **Scope** Runtime patches ([runtime/README.md](../../runtime/README.md)). Package only, no loader change.
- **Goes with** [0519](0519-a-characters-vertices-are-made-where-they-are-drawn.md), which keeps a character's opaque
  triangles in draws of their own.

## Context

- A ray that meets a triangle with an alpha test stops, asks the texture whether there is anything, and goes on. An
  opacity micromap answers that question inside the ray tracing hardware. Every material of an imported character has an
  alpha test, so nearly every one of its triangles stopped every ray: 95,011 of 95,501 in one character, while 45,177 of
  the 45,776 triangles of gm_construct are opaque.
- **A moving character was a new object in every frame.** The Model Hotloader writes the vertices of each part into three
  buffers in turn, and the renderer took an object for the one it had seen last only when it came from the same buffer.
  The map of where objects are did not help either: it looked objects up where they were first seen, because the vertices
  move in the world while the transform stays the same. So a character had no lighting history, and its parts rarely lived
  long enough to get a micromap.
- **Every micromap was made at one size.** Each triangle got 65,536 small ones, 16 KB, whatever its size: 1,703 MB for a
  character of 109,000 triangles. The budget is 1,536 MB for the whole scene, so requests were refused, about 3,000 times
  a minute in the user's game. gm_construct alone took 98 MB, and with four to ten characters it was 677 to 715 MB.

## Decision

1. **An object may come from up to four vertex buffers in turn** (`rtx.trackRotatingVertexBuffers`, on). The renderer
   looks first for an object that was drawn from this buffer. If there is none, it takes the nearest one with the same
   mesh and material whose buffers are not all known yet. So the buffer tells two identical characters apart that stand in
   each other. **The place corrects the buffer.** Two identical characters that appear in the same place in the same
   frame, as after a camera cut, can take each other's buffers and would then swap their histories in every frame. So a
   draw that follows on from another object at less than half the distance goes to that one, and a buffer that turns up in
   the same frame as another one of "its" object is taken away from it. A mix-up ends when the two are apart.
2. **The GPU measures and reads each triangle before anything is stored**
   (`rtx.opacityMicromap.building.perTriangleLevels`, on): how many texels it covers, and whether every texel that a
   filtered lookup can read on it is opaque, or transparent, or neither.
3. **A triangle that is the same all over needs no data.** Vulkan has special indices for that. A mesh of nothing but
   opaque triangles gets no micromap at all and is traced as opaque geometry.
4. **The others get small ones about as large as a texel** (`rtx.opacityMicromap.building.texelsPerMicroTriangle` = 1), at
   most 65,536 as before. Their order along the curve is hierarchical, so a coarser micromap decides the same or leaves
   more to the shader, never something else. On five characters up to 0.15 % of the surface is left to the shader now that
   was decided before. Near by the shader finds the same there. From a distance it reads a coarser mip level, so single
   pixels at far cut-out edges can come out the other way. Several requests share one micromap, because each takes 128 KB
   on this card before it holds anything.
5. **Characters get no micromap, only the opaque flag, and only where every mip level is opaque.** This holds for every
   object that is drawn from several buffers in turn.
   - An acceleration structure with a micromap cannot be updated. Building it anew in every frame costs 0.4 ms for one
     character, more than its rays gain (`rtx.opacityMicromap.bindToChangingGeometry` binds them all the same).
   - A primary hit reads the texture at the mip level of its distance. Next to a cut-out edge a triangle can be opaque in
     the finest level and fail in a coarser one. With the finest level alone, 170 to 330 pixels at the edges of hair and
     lace would differ from 100 to 900 units away, and change when a character stops. So the scan reads all levels down to
     eight texels.
   - The map and everything else that had micromaps before keeps the finest level, as before.
6. **A micromap belongs to content:** texture, alpha state, texture coordinates, indices. Its name is a hash of these, and
   it is looked up by that name whenever an acceleration structure is used. An object with another texture, alpha,
   coordinate or mask does not find the old one. An object with a damage mask or one that dissolves takes none. The
   coordinates are those in the traced buffer, and vertex colours that take part in the opacity count as new content
   whenever they change. Micromaps now also outlive a camera cut.
7. **The work is spread:** at most 32,768 triangles on the processor in a frame, the GPU's share within the old budget,
   and finished micromaps are taken into use in groups, since each group makes acceleration structures build again.

**On "the same picture".** The round began with the rule that the picture stays the same. The review's test scene showed
differences that the lane's own checks had missed (below). The user's word on it, 2026-12-23: "same picture was not exact,
small, very hard to notic difference is okay".

## Consequences

- **Memory of the micromaps:** gm_construct 5.8 MB instead of 98, with one character 5.8 and with four 5.9, both times
  instead of 98; gm_dark_forest 1.9 instead of 7.2 MB. In a full copy of a large installation the published renderer took
  677 to 715 MB with four to five characters.
- **The graphics card's time for one character** at 3840x2160, the states switched within one launch: 62 units away 12.99
  ms before and 12.76 ms now (all labelled passes; measured with the flag from the finest mip level, 85 instead of 83 % of
  that character's triangles); a close-up of a moving face 13.77 and 13.24 ms for one character, 13.70 and 13.59 with
  another beside it. Four characters at 150 units: 13.58 and 13.60, no difference. The gain depends on how many of a
  character's parts are opaque all over: 79 % of the triangles over five characters.
- **A map full of trees does not gain:** gm_dark_forest on a quiet machine 10.22 ms of the card before and 10.24 now. The
  frame, which the processor sets there, was 18.28 and 18.44 ms, the new way slower in all three pairs by 0.07 to 0.23 ms.
  The manager takes the same time in both; the difference is not explained, and a real cost is not ruled out.
- One triangle that fails the alpha test makes its whole draw stop every ray. Draws merged by texture would lower the 79 %
  to 75 %; merged and split into "never fails at any mip level" and "may fail", as in 0519, it is 85 %.
- **No old micromap with a new alpha:** 50 million bindings checked in two sessions on gm_dark_forest, through bullet
  hits, fading, another texture, parts off and on and camera cuts, 0 stale.
- **Two identical characters** in each other, side by side and one through the other, with two camera cuts: in 75,968
  draws none was followed to a place more than 8 units from its last one, but for two of 9 units in the frame after the
  first cut.
- **Moving characters are a little brighter without ray reconstruction:** 0.7 of 255 on average in the review's test
  scene, because they reuse light from earlier frames now, as everything else that moves does. A mesh without a micromap
  is updated in place, so rays into the last frame's scene meet this frame's shape, and the pixel gets too bright (the
  renderer's own source names this error). A skinned mesh with an opaque texture loses its micromap and joins them, 1.8 of
  255 brighter. With ray reconstruction, which is on with DLSS unless a player turns it off, both differences are under
  0.01.
- **A far sheet of strands** is 0.24 to 0.4 of 255 darker, and nearer to the picture without micromaps than before (mean
  difference 0.84 instead of 1.51).
- Static meshes that were refused for lack of memory before now get their micromap. Far away they then look like all
  others that had one.
- Texture coordinates that change alone, on a character that stands completely still, are not shown until its vertices
  move. That was so before and stays so.
- Cards without the micromap extension keep the old way for everything; they get no opaque flags either.

## Rejected

- **More memory for micromaps, or fewer levels for all:** a hair card needs the fine ones, a sleeve needs none.
- **Micromaps for moving characters** with acceleration structures of their own or merged apart: built and measured, 0.4
  ms more for building than the rays gain.
- **Micromaps for characters that stand still:** a visible change half a second after they stop, for 1 to 15 % of their
  triangles.
- **Leaving the buffer out of an object's identity,** with the nearest one always winning: two characters that walk
  through each other would swap parts.
- **The old size, 65,536 small ones, for every triangle that is not the same all over:** it would decide everything as
  before. Built but not measured, since it would take back some of the memory for a difference that nobody sees.
- **A second copy of each moving mesh's acceleration structure**, which would keep last frame's scene right and cure the
  brightness of everything that moves, for that copy's memory. A change of its own.
