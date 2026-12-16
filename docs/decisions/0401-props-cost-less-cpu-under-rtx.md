# 0401. Props cost less CPU under RTX

- **Status** Proposed 2026-12-16, on branch `claude/gifted-poincare-600c7b`, from the coordinating session's brief after
  the user's Frutiger Aero remaster found its frame held by props under stock RTX. Not merged: a commit on `main`
  publishes the Workshop package, so the merge waits for the user's word.
- **Scope** The Remix runtime (runtime patch 0139, `rtx.reuseGeometryHashes`) and the RTX fixes' client module, both
  builds (the fixes' twenty-fifth native patch,
  [rigid-hardware](../../packages/fixes/licenses/oversized-skinning/rigid-hardware/README.md), `r_hwskin_rigid`). No
  Lua, loader or package-setting change.

## Context

The user's map gm_frutiger_aero has 3,738 static props (770 models) and 320 dynamic ones. Under the published package
it ran at 5-6 frames a second at 3840x2160 with the GPU a quarter busy ([the report](../handover/props-cpu-report.md)).
The package switches the engine's and the client's frustum culling off (`rtx_patch_frustumcull_engine`,
`rtx_patch_frustumcull_client`), so every prop the camera's vis area holds reaches Remix every frame whatever the
view's direction, and with `r_novis 1` that is the whole map. Profiling the game's threads (`tools/qa/cpu_sampler.py`)
in the PoC found two costs per prop per frame, both repeated work on unchanged data:

1. **The runtime hashed every draw's geometry again each frame.** For each ray-traced draw the D3D9 front end
   schedules a job on its two geometry workers that sorts and deduplicates the draw's indices and hashes its positions
   and texcoords vertex by vertex, and a second job for its bounding box. A static prop's buffers do not change
   between frames, so neither do its hashes. With about 15,700 draws a frame both workers were saturated
   (`XXH3_64bits_withSeed`, `deduplicateSortIndices`, 115 ms of work per frame each); the CS thread waited in
   `finalizeGeometryHashes` and Source's render thread waited for room in the draw queue behind it. In a start from the
   main menu this alone set the frame: 104-118 ms. Eight geometry workers instead of two (an option file, measured)
   took it to 45-76 ms at the cost of 9-11 busy cores.
2. **In a start with cheats on, Source skinned every prop on the CPU.** The package's session settings hold
   `mat_softwareskin 1` (a menu start's New Game puts it back to 0 with the other cheat variables, the console's `map`
   keeps it), and studiorender then skins every mesh into a dynamic vertex buffer in world space each frame: 182 ms of
   a 292 ms frame on the render thread in `studiorender.dll`. The rewritten buffers also defeated any reuse of hashes,
   and every prop became geometry of its own (world-space vertices), where the hardware path draws a model's static
   buffer with a world matrix. A model of one bone (a `$staticprop`) has nothing to skin; the hardware path is how a
   menu start draws it.

## Decision

- **Runtime patch 0139, `rtx.reuseGeometryHashes` (on by default).** Each D3D9 buffer gets an identity no other buffer
  of the process gets and a count of the writes to its bytes: every lock that may write, every unlock and
  `ProcessVertices`. A draw whose position, texcoord and index sources are all static (not `D3DUSAGE_DYNAMIC`), held by
  no lock and read from their current slice is looked up under a key of those sources' identities and write counts,
  the byte offsets, strides, formats and index range read, the counts and topology, the descriptor, layout and vertex
  shader hashes and the hash rule. A hit takes the stored hashes and bounding box through a job that only copies them;
  a miss hashes as before and the first finished job stores its result. Entries unused for 600 frames are dropped
  every 64 frames, all of them when the option is turned off or more than 262,144 are kept. The draw statistics line
  (`rtx.logDrawPreparation`) counts hits, misses and ineligible draws.
- **The fixes' twenty-fifth native patch, `r_hwskin_rigid` (on by default, not archived).** While the
  `R_StudioRenderFinal` hook draws a model of exactly one bone, studiorender's software-skin bit (config byte `0x24`,
  bit `0x02`, ADR 0400's measured layout) is cleared and put back afterwards, so the engine draws it on its hardware
  path as in a menu start. Models of several bones keep the software path of a console start; a menu start is
  unchanged (the bit is already clear there). A nested draw starts from the engine's byte.
- Both switches stay, for an in-session comparison and as a way back.
- Frustum culling stays off: the brief's order was to bring the per-prop cost down first, and culling would cost the
  shadows and reflections of props outside the view.

## Consequences

- gm_frutiger_aero at 3840x2160, one PoC launch switching both changes off and on at the same eight cameras: the
  median frame 198 ms to 72 ms in a console start (each change alone about 190-210 ms at the atrium view), and 109-117
  ms to 36-42 ms in a menu start's settings. About 93% of the ray-traced draws take stored hashes, from about 2,600
  entries for the whole map; the geometry workers idle most of the frame.
- The render thread is now the limit on such a map (about 97 ms a frame at the heaviest view: the runtime's front end,
  studiorender's hardware draws, the material system), spread over every draw; fewer draws (culling) or a cheaper draw
  path is what is left.
- Geometry hashes are unchanged: the runtime's geometry-hash debug view gives the same colour to every object with the
  reuse on, off and on again, so replacements and acceleration structures keyed by those hashes see the same values.
- A console start now draws rigid models exactly as a menu start always has (the same pictures; see the report for the
  map's glass, which varies within sessions on both paths). Static props of the same model should share one
  acceleration structure in console starts too, as in menu starts (inferred: their hashes are the model buffer's).
- A buffer an application writes without a lock (undefined in D3D9) could keep stale hashes for a static buffer; every
  lock and unlock advances the count, and dynamic buffers are never looked up.
- Little memory: one entry (the hashes, a box, a lock; about half a kilobyte with its key) per distinct static draw
  range, about 2,600 on gm_frutiger_aero.

## Alternatives

- **More geometry workers** (`rtx.numGeometryProcessingThreads`): measured 2.3x in the menu start, but by hashing the
  same bytes on four times the cores, which a player's CPU of six or eight cores does not have to spare.
- **Frustum culling with Remix's object anti-culling** (the remaster's choice, `frartx_cull`): 31 ms at the atrium view
  in the same session, but a prop outside the view casts no shadow until seen; kept as an option for a later round if
  the user wants it.
- **`mat_softwareskin 0` for every model in console starts**: the session settings keep it at 1 for skinned characters
  (RESEARCH.md: "with 1 every model draws right"); only one-bone models are known to draw the same either way.
- **Hash on the render thread with a cheaper hash**: still repeated each frame for unchanged data.
