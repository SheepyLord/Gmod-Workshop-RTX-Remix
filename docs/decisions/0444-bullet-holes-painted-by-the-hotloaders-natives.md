# 0444. Bullet holes painted by the Model Hotloader's natives

- **Status** Accepted 2026-12-21, merged on 2026-12-22 and shipped off until the user has tried it, on the user's
  "Review and merge all items" of 2026-12-21. Its rule for what tears by name and what a hole costs:
  [ADR 0453](0453-bullet-holes-before-anyone-turns-them-on.md). Phase 2 of the plan for GitHub issue 41
  ([issue41-hotloader-damage-plan.md](../handover/issue41-hotloader-damage-plan.md)), started on the user's "Start phase
  2" of 2026-12-21, under their decisions of 2026-12-20: holes painted into the texture with the PBR kept, smooth and
  blending well; Model Hotloader characters only; clothing and accessories tear by default; off until the user has tried
  it.
- **Scope** The Model Hotloader's natives (`source/bullet-damage.patch`) and test commands in its Lua
  (`mmdhl/damage.lua`, behind `mmdhl_damage_test`, 0). It calls runtime patch 0152
  ([ADR 0443](0443-a-damage-mask-per-draw-in-the-runtime.md)). Nothing reacts to weapons yet (phase 3); no loader change,
  no changelog line.
- **Report** [issue41-phase2-report.md](../handover/issue41-phase2-report.md).

## Context

- Under RTX Remix the Hotloader skins a character on the CPU (Remix refuses hardware skinning, so the first draw blocks
  it), and each frame's snapshot holds every vertex where it is drawn, in Source units, with its current UVs. The
  renderer draws each part alone through per-part index lists, on Source's render thread with queued rendering.
- The runtime's mask is set per thread for the draws that follow (ADR 0443); phase 1 measured that a mask set from Lua
  on the main thread never reaches the draws of the render thread.
- Many characters map two parts of a garment onto the same texels (left and right sleeves); a mask on the whole part
  would cut both where only one was shot.
- The physical fingers already group a character's triangles by the bone that moves them and pose those groups' rest
  boxes with each bone's rest-to-world map (ADR 0419).

## Decision

1. **The search.** A model's triangles are kept in chunks of at most 64 that lie near each other at rest, by dominant
   bone (built once a model). A shot poses each chunk's box with its bone's map, grown by a fifth of its size and a
   hundredth of the model's, and tests exact triangles (both windings) only in the chunks its line meets, on the
   snapshot's drawn positions, only triangles RTX Remix draws (the alpha cut) of visible parts.
2. **Where the cut starts.** The first drawn surface is the hit. The cut starts at the first surface of a tearable part
   along the line, if that lies at most `through` (8 Source units) behind the hit: a bare arm or a strand of hair in
   front of a shirt lets the shirt tear; a shot into a face does not tear an ornament at the back of the head. The plan's
   "first tearable part the shot meets" with that limit.
3. **The brush, per texel.** Each candidate triangle's UV footprint is rasterized at the mask's resolution. Every texel
   takes its 3D point by barycentric interpolation and is cut by its distance to the shot's line: a soft edge at least
   one and a half texels wide, a ragged rim from three waves around the line (`fray`), within the depth behind the
   start of the cut (at least the hole's own radius, so a curved sleeve's rim is whole), and darkened over a fringe
   beyond the hole. Holes combine by the smaller alpha and the darker colour. A hole is round on the cloth however the
   UVs are stretched. Texels that no triangle of the part covers (the gutters between UV islands) within a texel of a
   painted triangle take its nearest point, so bilinear filtering at an island's edge reads the hole: a hole across a
   UV seam stays open.
4. **Damaged triangles and the split draw.** The triangles a shot reaches join the part's damaged set, with a new
   revision. The renderer draws a part with holes twice: its other triangles as they are, then its damaged ones with the
   part's mask set on the drawing thread right after the material's bind and cleared after the draws and a flush.
   Each pass has its own index lists and buffers per instance and revision; a frozen character's cached whole-part
   meshes are never used for a pass. The other sleeve of a mirrored pair keeps its cloth until it is hit itself.
5. **Masks.** 512 texels square by default (1024 on request), created at a part's first hit, only the touched rectangle
   uploaded; a mask a shot made and left untouched is released at once. At most 48 damaged parts and 160 MB of CPU
   copies per character; the masks go with the instance or `DamageClear`.
6. **What tears by default.** A part named for clothing or an accessory, or not named for skin, the face, the eyes or
   the hair, in English, Japanese, Chinese and Korean; a part named for the skin that the hair and clothing physics
   moves is cloth. Every part, or a list, on request.
7. **Bindings and test commands.** `DamageAvailable`, `DamageHit`, `DamageProbe`, `DamageClear`, `DamageInfo` and
   `DamageStats` on the client; `mmdhl_damage_shoot`, `mmdhl_damage_clear` and `mmdhl_damage_stats` for tests, each
   refusing until `mmdhl_damage_test` is 1.

## Alternatives

- **Setting the mask from Lua around the character's draw.** Phase 1 showed it reaches no draw with queued rendering.
- **The whole part drawn with its mask.** One draw instead of two, but a mirrored sleeve would get the other sleeve's
  holes.
- **Skinning candidates from the GPU palette** (the plan's note for hardware skinning). RTX Remix never draws a
  character with hardware skinning, and the masks exist only under RTX Remix: a shot asks for CPU vertices once and
  never meets a GPU snapshot afterwards.
- **A cut through everything behind the hit, as far as the shot goes.** Shots into a head or torso would tear clothing
  on the far side of the body.

## Consequences

- A damaged part costs one more draw a frame and its damaged triangles' buffers: in the PoC six damaged parts cost
  the Hotloader 0.14 ms of CPU and about 17 KB of upload a frame, the frame time within its spread. A shot costs
  0.9-8.5 ms on the main thread, and the first shot at a model about 21 ms more for its chunk index.
- Every rebuild of the Hotloader's natives changes its four binaries and their records.
- Each client paints from its own pose; phase 3 sends hits with a position on the hit bone.
- The default rule is by names: a part named for nothing it knows tears. Phase 3 adds the player's own choice per
  character.
