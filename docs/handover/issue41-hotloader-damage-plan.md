# GitHub issue 41: bullet damage on Model Hotloader characters, in the Hotloader (plan, 2026-12-20)

GitHub issue 41 (the user's, 2026-12-14): "Procedural Bodygroup Destruction does not work with Hotloader Models. A binary
module dedicated to translate pos to UV coverage is needed, vanilla approach is too heavy." The user's direction of
2026-12-20: the add-on's function goes into the Model Hotloader, with settings, instead of a standalone add-on, so the
Hotloader's native code can do the heavy work. Nothing is built yet.

**The user's decisions (2026-12-20):**
- Hotloader characters only; the standalone add-on keeps the game's own models.
- Holes painted into a texture, keeping the PBR, smooth and blending well.
- Clothing and accessories tear by default.
- Off, and not announced, until the user has tried it.

## Why the add-on does nothing on a Hotloader character

Found by reading the code (two read-only investigations of the add-on and of the Hotloader); not reproduced in a game.

- **No mesh to read.** The add-on reads the model's mesh with `util.GetModelMeshes`. A Hotloader carrier `.mdl` has
  none: its body parts are models without vertices and its VVD holds zero
  (`packages/model-hotloader/source/mmdhl/native/rig.cpp`, the body parts and the VVD written at 466-486). The add-on's
  cache build fails, the model is remembered as unreadable and later hits stop at once
  (`lua/bullet_break_simulator/cl_30_overlay.lua` 1081-1090, 3015-3023, 3474-3482).
- **No eligible body group.** The add-on cuts only meshes of body groups that have a blank option. A carrier's body groups
  are "Hide <material>" with "visible" and "hidden" (rig.cpp 466-474), so none qualifies
  (`cl_40_damage.lua` 903-922, 1112-1128).
- **Another renderer.** The native code skins the visible character with its PMX bones and MMD physics, and a client
  proxy entity draws it (`mmd_hotloader/lua/mmdhl/native_render.lua` 352-377). The add-on's RenderOverride redraws an
  empty carrier.
- **Too heavy in Lua.** One imported character has 83 parts and 292,308 triangles (RESEARCH.md, the Mesh Separator's
  section). Per hit, the add-on skins and tests triangles in Lua and subdivides the coverage in Lua. It draws that
  coverage with one `surface.DrawPoly` per UV triangle, 256 a frame, up to 16,384 per material
  (cl_40_damage.lua 152-179, 4282-4405).
- **Textures and RTX.** The add-on paints damage into the alpha of a render-target copy of the base texture. Under RTX
  Remix a character's PBR (rpai's `ai_pbr`, imported game maps, ToPBR) is found by the albedo texture's hash. A copied
  or painted albedo has another hash, so every damaged part loses its PBR, and each copy costs a full texture's memory.

## What the Hotloader already has

- **The drawn mesh on the CPU.** Under RTX every vertex is skinned on the CPU (Remix's fixed-function renderer blocks
  hardware skinning, renderer.cpp 284-287) into an immutable snapshot of world positions, normals and current UVs
  (`runtime.hpp` 282-302, 438; `model.cpp` 767-818). The model keeps its indices, each part's index range, and the rest
  vertices with bones and weights.
- **Per-triangle index lists per instance.** The renderer builds each part's index lists through filters (first person,
  soft alpha, and under RTX a keep mask with a revision, `RemixCutout`). It rebuilds them only when a revision changes
  (renderer.cpp 680-700, 1020-1046). One more filter can draw a part's damaged triangles separately.
- **A fast triangle index.** Physical fingers keep, per model, the triangles grouped by dominant bone in chunks of at most
  96 with rest bounds, each triangle's part, and whether physics moves it (hair, clothing) (`hands/system.cpp` 20-105).
  A hand step against them costs 0.15-0.18 ms (physical-fingers-report.md).
- **The character follows its entity.** `mmdhl.GetInstance(ent)` names the drawn instance, and an NPC's instance passes to
  its corpse (`instances.lua` 94-111). The Hotloader's server already sees damage to carriers (`active.lua`).
- **Textures from memory in the runtime.** The Remix API creates a texture from memory and updates a rectangle of it
  (`CreateTextureFromMemory`, `UpdateTextureFromMemory`, API 0.1000.4).

## Design

### Holes painted into a damage mask, the PBR kept

- **The material is left alone.** The albedo, the material and so the PBR the runtime finds by the albedo's hash stay
  as they are.
- **A damage mask per part.** Each damaged part of a character instance gets its own small RGBA mask texture, 512 or
  1024 texels square in the part's UV space. Alpha is how much of the surface is left. Colour is a darkening and fraying
  near the edge.
- **The runtime applies it per draw.** Right before the Hotloader draws a part's damaged triangles, it names that part's
  mask to the runtime. The runtime keeps the material, multiplies its opacity by the mask's alpha and its albedo by the
  mask's colour at the surface's UV, and alpha-tests the result. The PBR's normal, roughness and metal maps are
  untouched.
- **Smooth.** The mask is bilinear-filtered, so the alpha test cuts a smooth curve. The brush is computed per texel from
  the texel's 3D point (barycentric) and its distance to the shot line. A hole is therefore round on the cloth however
  the UVs are stretched, and continuous across UV seams.
- **Blends well.** Holes compound. A procedural fray (noise along the edge) and a darker fringe in the colour channel
  blend the hole into the cloth around it.
- **Mirrored UVs.** Many characters map the left and right sleeve onto one texture region. The renderer therefore draws
  only a part's damaged triangles (those a shot's capsule touched) with the mask, and the rest of the part without it.
  The other sleeve, which shares texels but was not hit, keeps its cloth. Only where both mirrored halves are hit do
  their holes share texels.

### The runtime patch: a per-draw damage mask

- **Plain exports of the runtime, outside the API's interface table**, as `rtxposter_*` is (which the engine guard
  uses). The Hotloader needs no Remix API initialization, so the process-wide API version stays where the RTX fixes set
  it. The exports create, update a rectangle of, and destroy a mask texture, and set or clear the mask for the draws that
  follow on the calling thread.
- **Draw-call state and surface data.** The draw gets the pending mask, and its surface carries the mask's texture index
  and makes the draw alpha-tested. The shaders multiply opacity and albedo by the mask where the material's own opacity
  and albedo are read, in the primary and the any-hit paths.
- **Opacity micromaps.** Surfaces with a mask stay out of them, since their opacity changes with every hit. They are
  only the damaged triangles, so their any-hit cost is small.

### The native hit and paint (the Hotloader's client natives)

- **Shape.** A capsule along the shot, of the add-on's radius from damage (0.5 x sqrt(damage / 5) units, scaled by a
  setting). It runs from the first visible surface the shot meets to a depth limit inside.
- **Search.** The fingers' chunk index, its bounds posed with the current bone palette, culled against the capsule.
  Exact triangle tests run on the snapshot's positions. Where vertices are skinned on the GPU, candidates are skinned on
  the spot from the palette; there is never a full CPU publish.
- **Layers.** The first tearable part the shot meets is painted. Parts under it are painted only within a depth setting,
  so a shot through a coat does not also mark the body unless the player allows it.
- **Paint.** Each candidate triangle's UV footprint is rasterized at the mask's resolution. Each texel takes its 3D
  point and is eroded by its distance to the shot line, with the fray. Only the touched rectangle is uploaded. The
  triangles touched join the part's damaged set, with a revision, so the renderer rebuilds the index lists of that part
  alone.
- **Clearing** an instance frees its masks.

### Settings (the Hotloader's spawn menu)

- Damage on imported characters: off by default, and out of the changelog and Workshop page until the user has tried it.
- Which parts can tear:
  - default: clothing and accessories, that is, parts not named as skin, face, eyes or hair (in the languages the
    Hotloader's names come in) plus cloth that physics moves;
  - or every part;
  - or the player's own choice per character, kept with the character like its body-group presets.
- Hole size and fray; holes per character (the oldest is dropped past it); mask resolution (512 or 1024); cut through to
  inner layers.
- Who takes damage: ragdolls, NPCs, players, corpses.
- Clear damage: a button, a console command, the character's right-click menu.

### Hits and the network

- **Server.** A damage hook on Hotloader carriers (ragdolls, NPCs, players and corpses; bullets first, then buckshot and
  blasts as settings allow) sends each hit to the clients that see the entity: entity, hit position relative to the hit
  bone, direction, damage and type. It is rate-limited per entity and keeps the last 64 hits per entity for players
  who join later.
- **Client.** One native call per hit does the search and the paint. Lua gets a summary for effects: the part hit, the
  point on the visible mesh and the texels painted.

### The standalone add-on

It stays in the package for the game's own models and learns to leave Hotloader carriers alone (`mmdhl.IsMMD`). That
also ends its "mesh cache build failed" messages for them.

## Phases

1. **The runtime's per-draw damage mask.** The exports, the draw state, the shaders, opacity micromaps left out. A test
   draw with a mask in a test copy shows the PBR kept and a smooth alpha-tested edge.
2. **The native hit and paint, and the split draw.** The capsule search on the chunk index, the per-texel brush, the
   masks and their uploads, the damaged-triangle sets and the renderer's masked draw. CTest cases on made-up meshes: a
   plane, a two-layer sleeve, mirrored UVs, a moving bone. A console command that shoots along the view, for tests.
3. **Hits in the game.** The server hook, the network message, the client call, the settings with the user's defaults,
   and translations.
4. **Players who join later, corpses, duplicates and saves.** The hit log replayed, the masks kept from NPC to corpse,
   dupe data.

## Costs and risks

- **The runtime patch** reaches the draw state, the surface data and the alpha paths of the shaders. That is the largest
  piece, and every later runtime merge carries it.
- **Every rebuild of the Hotloader's natives** changes all four of its binaries (about 6.4 MB of xz in Git LFS), with a
  source patch, `Source.md` and the build records, as the Mesh Separator and physical fingers did.
- **The mask must reach the right draw.** The Hotloader's draw code runs on Source's render thread and the runtime's
  draws follow it in order. That the material system issues each part's D3D9 draw inside its draw call is to be
  checked first, in phase 1.
- **Memory.** A mask is 1 MB at 512 and 4 MB at 1024 per damaged part and character, with a CPU copy. Caps per character
  and in total, freed with the instance.
- **What a hole shows** is what is under it: the inside of the cloth, the body, or nothing if the part is single-sided.
- **Each client paints from the same hits with its own pose**, so holes can differ slightly between players.

## Tests

- Runtime: the exports' argument checks and a texture's lifetime; in a test copy a masked draw keeps its PBR (the
  albedo's replacement still drawn) and cuts where the mask's alpha is below the threshold.
- CTest in the Hotloader: the capsule against chunks (hits, misses, a bone moved since rest), layers, the brush's per-texel
  3D distance across a UV seam, mirrored UVs left whole, dirty rectangles, the damaged-triangle revision.
- Lua harness: the server's filter and rate limit, the message, the hit log, the settings' defaults.
- In a test copy: an imported character with rpai PBR shot as a ragdoll, an NPC and its corpse; time per hit and per frame
  with holes; the PBR around a hole unchanged; a second copy joining a listen server late.
