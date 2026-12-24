# The performance round "turbo": more frames, fewer stops, less memory

Claude, 2026-12-23, with a lead and twelve agents, each on one part ("lane"). On `claude/turbo` from `13f8186c4` (whose
package is that of the fifth upload), renderer on the fork's `claude/main-0162` from 0153's `6665f3b57`. The round took
over 48 package and 22 renderer commits of a local study by Codex ([plan](perf23-plan.md)), reviewed each of them, took
two renderer commits out again and went on.

**Measured** means read in a session of this round or in a program of its own. **Inferred** means worked out from measured
numbers and the code.

## What was asked

The user (RTX 5090, 64 GB of memory, 3840x2160 with DLSS Performance and ray reconstruction, often with frame generation)
found the game slow, and one imported character far too expensive. They wanted more frames, no sudden stops, less video
memory and less memory, in the render thread, the GPU passes, the Lua hooks, the loading of textures and the loading of
characters.

**The same picture.** The round began under the rule that no quality setting, sample count, resolution, distance or
physics rate drops and that the picture stays the same. When the review's test scene showed a difference of one to two of
255 on moving meshes, the user said: "same picture was not exact, small, very hard to notic difference is okay" (20:15
that day). What a player could notice stayed ruled out: an area that is brighter or in another colour, flicker, ghosting,
swapped or lagging things, wrong texture hashes. The trade-offs refused on 2026-12-01 stay refused ([round
3](perf-round-3-report.md#the-options-with-a-trade-off-measured-nothing-changed)).

## Where the time and the memory went

From the log of the user's own last session (50 minutes) and the round's first sessions:

- **Each new character froze the game for one frame of 170 to 426 ms**, in which its RTX textures and the game's own were
  read, hashed and copied (127 to 436 MB).
- **A character beside a busy program:** 6.3 ms a frame without it and 12.3 with it (`cpu-prof1`, 1920x1080, compilers
  running). On a quiet machine the same character cost 0.4 to 1.1 ms at 3840x2160 (`base-1`). The work of a frame was
  shared between 30 threads, and the frame waited for the last of them.
- **At 3840x2160 the graphics card is the limit** (97 % busy): indirect light 2.1 ms, DLSS with ray reconstruction 2.1,
  RTXDI 1.7, primary rays 1.0, the radiance cache 0.8, sky and clouds 0.9, buffer uploads 0.45 of about 13 ms.
- **Memory:** 24.7 GB for the game's process: 11.0 GB of video memory, which Windows counts as the process's, 7.2 GB of
  system memory that the card can read, 6.5 GB of heaps. 3.9 GB were second copies of game textures, 1.9 GB video memory
  that was allocated and unused, 1,256 MB opacity micromaps, and a character's request for 197 MB more was refused some
  3,000 times a minute.

## How it was measured

- **Two test copies** of the public build on a desktop that is never shown: a small one (gm_construct, 20 characters) and
  a full copy of a large installation (48 packages, 535 characters, 467 saved carriers). One session per copy at a time.
- **One launch, the option switched inside it, in turns** (a b a b). Two launches differ by 4 to 8 % on the same card, so
  a comparison across launches needs DLSS as the yardstick. A difference smaller than the spread of equal windows is no
  difference.
- **What a session may be used for.** Without the card to itself a session's times mean nothing; its pictures, memory,
  counts and logs do. "The card to itself" keeps other games and GPU tests away, "timing" also every build. Every session
  records what other programs did ([ADR 0465](../decisions/0465-a-crash-counts-only-on-a-quiet-machine.md)).
- **Offline first:** old and new code on the same real data, bit by bit, wherever that was possible.
- **Withdrawn sessions** are not quoted here: one test's leftover file distorted several of them, others ran with too
  little memory. The lab, its sessions and the lanes' full reports lie under `out/lab` of the round's worktree
  (`out/worktrees/turbo` of the main checkout).

## The whole against the released package

The released package as it is against the finished one, whole, each start by itself on a computer that every session recorded
as quiet (`main-r1`, `main-f1`, `main-f2`, `main-r2` in this order, then `agency-r1`, `agency-f1`, `dance-r`, `dance-f1`,
`dance-f2`; plans `final-main.json`, `final-agency.json`, `final-hllua.json`). Milliseconds a frame, frames a second in brackets.

| | Released (0153) | This round |
|---|---|---|
| gm_construct at 3840x2160, map alone | 13.59, 11.71 (74, 85) | 10.43, 10.51 (96, 95) |
| with one 131,000-vertex character | 12.53, 12.53 (80, 80) | 10.89, 10.92 (92, 92) |
| with four characters | 14.51, 14.49 (69, 69) | 11.36, 11.14 (88, 90) |
| the slowest hundredth of frames with four | 20.4, 20.5 | 13.6, 13.2 |
| gm_csgoagency at 1920x1080 | 10.87 (92) | 6.87 (146) |
| the same with 600 props in view | 14.10 (71) | 9.22 (108) |
| 535 characters installed, 3840x2160, two dancing | 15.57 (64) | 12.74, 12.86 (78, 78) |
| longest frame of a session's first spawn | 128, 855 | 78, 101 |
| that character stands after | 6.0, 7.2 s | 1.6, 1.7 s |
| a map's start with 535 characters, by the package's own count | 24.0 s | 13.0 s the first time, 6.7 s later |
| the game's private memory, map alone / four characters | 8.7 to 9.1 / 13.4 GB | 7.4 to 7.7 / 11.0 GB |
| the same with 535 characters installed and two dancing | 15.3 GB | 11.6, 11.9 GB |
| the client's Lua memory there | 474 MB | 69, 70 MB |
| video memory, map alone / four characters / gm_csgoagency | 4.6 / 6.0 / 3.2 GB | 3.9 / 5.9 / 2.4 GB |

- **The small installation's map start did not change:** 5.4 to 5.5 seconds in both, once its files were in memory. The gain
  at a map's start comes from the library's size.
- **At 3840x2160 the graphics card stays the limit** (96 to 97 % busy in both). On gm_csgoagency it is the processor.
- gm_csgoagency and the released package's part of the last table row were started once, the other rows as listed.

## What went in

Every number is from one launch with the old and the new way in turns unless it says otherwise.

### Drawing and moving characters

| What changed | Measured | Record |
|---|---|---|
| A character's vertices are made where they are drawn; parts that look alike share a draw until something first changes one of them; half-transparent ones keep the old way | Draws 68 -> 27 for one character, 193 -> 68 for four. Four at 1920x1080: 11.66 and 12.84 -> 9.03 and 9.81 ms a frame with the round's first renderer, 8.28 and 11.02 -> 7.26 and 10.32 with a later one (other programs used 96 to 99 % of the processor). One character, or the card as the limit: no difference | [0519](../decisions/0519-a-characters-vertices-are-made-where-they-are-drawn.md) |
| Its vertices go to the card on the transfer queue | The card's work at 3840x2160: one character 12.67 -> 12.16 ms, four 14.74 -> 12.59 (`geo-up4k`, the card to itself). 8.8 MB more video memory for each | [0525](../decisions/0525-mesh-uploads-on-the-transfer-queue.md) |
| The renderer recognises a moving character from frame to frame; opacity micromaps get the size each triangle needs, characters only a flag | A close-up at 3840x2160 13.77 -> 13.24 ms of the card, another 13.70 -> 13.59; four at a distance and a map full of trees: no gain. Micromaps on gm_construct 98 -> 5.8 MB (two sessions) | [0523](../decisions/0523-moving-characters-keep-their-history-and-micromaps-are-sized-per-triangle.md) |
| A dance no longer looks its dancer's carrier up at every bone; expression weights go as numbers | A dance's step on the server 178 -> 77 microseconds; the weights 134 -> 60 microseconds a frame on the client | [0516](../decisions/0516-a-dance-reads-what-it-needs-in-its-countdown.md) |

### New characters

| What changed | Measured | Record |
|---|---|---|
| The RTX textures and the game's own are hashed, read and copied from the moment the game has filled them | In the frame of the first draw the released renderer read 265 to 528 MB (165 to 725 ms on the command thread), this one nothing in three of three spawns (two sessions) | [0524](../decisions/0524-a-new-objects-textures-are-loaded-before-its-first-draw.md) |
| Both ends of a hosted game load a character once, the server makes it in parts, files are asked for without opening them, work that waits for the renderer runs at a frame's end | Loading a 131,000-vertex character for both ends, offline: 4,824 -> 1,052 ms, 238 -> 57 MB. Its first spawn in the game, from the click: 4.59 s with the state before this part (`load-t1`), 3.85 s on a computer that was half as fast that time (`load-t4`). The same one again: 0.04 to 0.05 s, longest frame of ten returns 16.5 to 19.4 ms (`load-end2`, 1920x1080, other programs at 91 % of the processor) | [0517](../decisions/0517-a-character-is-loaded-once-and-made-in-parts.md) |
| The library and the saved carriers are briefs from an index | Live Lua after a map's start: client 285 -> 43 MB, server 160 -> 14 MB (one session each) | [0514](../decisions/0514-the-library-keeps-briefs-of-its-characters.md), [0515](../decisions/0515-saved-carriers-are-read-at-their-first-use.md) |
| A dance reads its files in its countdown | The first dance of a session: longest frame 5.8 -> 0.26 s, both on an overloaded computer | [0516](../decisions/0516-a-dance-reads-what-it-needs-in-its-countdown.md) |

### On any map

| What changed | Measured | Record |
|---|---|---|
| The current options are compiled into the path tracing shaders (NVIDIA); small passes run beside large ones | The median frame at 3840x2160 with one character, three pairs: 12.14, 12.15, 12.42 -> 11.73, 11.56, 11.29 ms; with the user's own options, two pairs: 11.94, 12.16 -> 11.73, 11.60 (`gpu-fin1`, other programs used 93 % of the processor; two of the large versions were not ready yet in most windows). Passes side by side: 0.18 to 0.54 ms less in five pairs | [0527](../decisions/0527-options-compiled-into-the-path-tracing-shaders.md) |
| The RTX fixes' texture tracker remembers what cannot change | Its share of the render thread on gm_csgoagency 5.41 -> 1.54 ms, with 600 props 7.85 -> 1.51 (a fully loaded computer; shows the direction, not the size) | [0513](../decisions/0513-what-the-texture-tracker-costs-a-repeated-draw.md) |
| The renderer's front end does less for each draw | 1.60 to 1.90 -> 0.84 to 1.22 microseconds of the game's thread, offline | [0526](../decisions/0526-the-frames-threads-and-a-draws-preparation.md) |
| Merged acceleration structures are found by name | gm_csgoagency: 1.312 -> 0.768 ms of the command thread (quiet); the frame stays as long there | [0525](../decisions/0525-mesh-uploads-on-the-transfer-queue.md) |
| The night sky image is read in the background before it can be seen | At 3840x2160 on a busy computer the four frames that read it took 27 to 222 ms in two evenings; now the longest frame there takes 14 to 15 (`night2`) | [0524](../decisions/0524-a-new-objects-textures-are-loaded-before-its-first-draw.md) |
| The package's Lua works when something changed | Garbage a frame in an empty scene 214 -> 8 KB, with four characters 245 -> 19 KB; collections in a session 121 -> 6 or 7 (two sessions) | [0520](../decisions/0520-the-packages-lua-works-when-something-changed.md) |
| The labels of spawned RTX lights and the toolgun's screen are drawn as meshes | Ten lights in view 3.1 and 3.5 -> 0.9 and 1.1 ms a frame (`lua-w9`); the screen 843 -> 273 microseconds as polygons and less as one mesh (`lua-w4`) | [0520](../decisions/0520-the-packages-lua-works-when-something-changed.md) |
| Codex's study of the Lua on busy maps and of a character's loading and drawing | Reviewed: 46 of 48 commits right as they were, 2 corrected | [0466](../decisions/0466-bounded-lua-work-on-busy-maps.md), [0467](../decisions/0467-character-loading-and-drawing.md) |

### A busy computer, and memory

| What changed | Measured | Record |
|---|---|---|
| The renderer's frame threads run one step above normal, a waiting thread runs queued work itself | The command thread's longest wait for a worker 8.7 -> 0.8 ms on a full processor (`cpu-busy1`) | [0526](../decisions/0526-the-frames-threads-and-a-draws-preparation.md) |
| A frame's shared work on characters uses eight lanes instead of thirty | As fast on a quiet computer | [0519](../decisions/0519-a-characters-vertices-are-made-where-they-are-drawn.md) |
| Idle copies of game textures are packed | 5,548 -> 827 MB after ten characters, with a test switch that packs everything; the final rule leaves about half a gigabyte more | [0522](../decisions/0522-idle-copies-of-game-textures-are-packed.md) |
| Memory lies by how long it stays | Video memory allocated and unused 396 to 832 -> 163 to 309 MB (two different sessions) | [0518](../decisions/0518-memory-lies-by-how-long-it-stays.md) |
| Code compiled while loading is thrown away once per map | 300 of 300 unsafe stores before, 0 after, offline | [0521](../decisions/0521-code-compiled-while-loading-is-thrown-away-once.md) |

## The same picture: what is proven

- **Models:** every field a load fills is identical for 535 of 535 characters. Every vertex of every draw of the new
  skinning equals the old way's, and that the released natives', over 7,600 poses; a review of its own compared 12.8
  million vertices more, drawn late and by two threads.
- **Bytes on the card:** 27,930 uploaded vertex buffers and 142 images read back in the game, none different. Texture
  hashes equal a fresh calculation.
- **Draws:** 1.3 million draws reach the scene with the same digest from the old and the new front end. The texture
  tracker's self-check compared 4.8 million decisions in the game, none different.
- **Micromaps:** no small triangle of five characters is decided otherwise than before, but up to 0.15 % of the surface is
  left to the shader now; 50 million bindings checked in the game, none stale.
- **Lua:** the render guard over 1.8 million lines, the sky's options over 1.2 million, the draw fix over 1.6 million,
  dances over 2.4 million: the same calls and answers as the released package.
- **The review's scene** (240 frames averaged, against the released renderer), for the parts 0154 to 0161 together: with
  ray reconstruction the same picture, 0.03 of 255 brighter in the mean, but for a far sheet of strands, 0.24 darker.
  Without a denoiser a skinned mesh is 1.8 brighter, moving meshes 0.7, for the reason in ADR 0523. That is what the
  user's word covers.
- **The packaged file itself** ran in that scene with ray reconstruction: 8,337 and 8,409 of 518,400 pixels are more than
  one of 255 away from the released renderer's (two noise patterns, 4 and 13 of them more than 20, the largest 38); two
  runs of the released renderer differ in 4,719. The compiled options on against off are as far apart as two such runs
  (ADR 0527). In 30 frames of a walk through the scene, past 170 decals, its decals, colours, normals, depth and both
  motion pictures are in every pixel those of the build with the parts 0154 to 0158.
- **Vulkan's validation layer**, with its checks of synchronisation: over the texture test the same messages in the same
  numbers as with the released renderer; over a test with moving meshes one new kind, traced twice and no fault (ADR
  0525). Frame generation, water, glass and portals were not in these tests.
- **Pictures of the game** were compared for the new skinning (inside the noise) and the texture tracker (one pair each),
  and four hours of a dusk for the night sky image.

## The finished package

- **The gate's Python part** on the finished runtime and natives (`4b6108754`): conventions and 3,520 tests, none failed.
  The Model Hotloader's native suites passed with their last source (24, 27, 61, 134 and 279 checks). No C++ of the
  loader, the engine guard, the load accelerator, the glass or the VR module changed in the round.
- **The renderer's unit tests**, 138 with the packaged file: three crash as they do with the released renderer, because
  they need the game's folder (`test_d3d9_clear_pixels_eager` and `_deferred`, `test_remix_api_scene_lights`). A fourth,
  `util_threadpool`, ended twice with a damaged heap: two tasks of the test itself wrote one list at the same time. That
  part alone, 20,000 rounds, ended so in 8 of 8 runs; corrected, 160,000 rounds and 48 of 48 whole runs passed, so the
  pool is right. Four tests of NVIDIA's libraries that fill up to 32 GB each were not run.
- **Windows Defender:** the archive and its 2,536 unpacked files are clean.
- **The dev branch** (build 27327625) and **the x86-64 build** of 2026-11-12: a character, props, an NPC and the toolgun
  with the first finished package, no Lua error. The second finished package did the same on the public build. The dev and
  the public copy were byte-identical after the package was taken out. The fixes' module for the x86-64 engine ran in a
  game for the first time.
- **Beside the user's own add-ons:** copies of the Lua of 137 of them, their renderer settings and their remaster of
  gm_construct, in the copy with 535 characters. Three errors in the console, all of two of those add-ons.

## Tried and dropped

- **A character's pictures in strips**, so that a 4096 x 4096 picture no longer holds the game up for 90 to 120 ms: built
  and switched off. In the first session in which they ran they gave each picture up at its first strip. Corrected, they
  give what the game loads, but nobody has reviewed the correction and no spawn has run with it (ADR 0517).
- **A JSON decoder of the natives' own**, twice as fast as the game's: its last bits are more exact than the game's (a
  tenth of the numbers differ in the last place, none is another 32-bit float), and one carrier decoded in two ways could
  have become two.
- **Settled merged structures built again for trace speed**, 250 lines for 0.09 of 11.5 ms; a character's structure
  rebuilt in every frame, 0.35 to 0.53 ms slower.
- **Micromaps for moving characters:** 0.4 ms more for building than the rays gain. For characters that stand still: a
  visible change after they stop.
- **Leaving out the shadow ray for a light that adds nothing, and one opacity path for all shadow rays** (from Codex's
  study): 0.04 ms each, and direct light came and went on edges.
- **Reordering RTXDI's loop over the candidates:** 0.706 to 1.346 ms.
- **Replacement textures that go for their age:** 134 to 725 ms in the frame that draws them again. **Keeping the images
  drawn last:** the long frames of a return stay. **Shared targets** (34 MB): not proven for every debug view.
- **Helper threads for the vertices of a draw** and non-temporal stores: slower. **Several threads for the first clearing
  of a large texture's memory:** no faster than one.
- **Savings on the card that would change the picture a little**, looked for after the user's word: none kept. All clouds
  together are 0.56 ms of a frame, the sky library's Medium level 0.22 (noisy in motion by its own notes), the radiance
  cache's training 0.62 (the user decided on its four rounds), particles in reflected light 0.12 (one pair each,
  `gpu-fin1`).
- **Holding a new object back for some frames:** nothing is left to hide.
- **Loading fewer materials at a map's start:** 0.7 s less loading for a hitch at the first use of an effect.

## What went wrong on the way

The reviews, the sessions and a second reading found faults in the round's own work before anything was published; all are
corrected. In Codex's study two package commits needed a correction, both in the repository's own checks and records, and
two renderer commits were taken out.

- **A list of the character library that Lua could free while it was in use.** A test game crashed on a freed table. The
  machine was busy, so the crash itself is inconclusive, but the fault in the file is real: 88 of 4,000 loads were left
  with it. The search turned up 19 places of the same kind in the released package. All are corrected, a flush after
  loading takes what other add-ons leave (ADR 0521), and two repository tests hold the rule.
- **The render guard could hang** when a callback waited in a coroutine; a record was used again too early.
- **A reader of a character's vertices could get none** right after an expression, and a merged draw changed when an
  expression touched one of its parts.
- **An effect material could wait up to 20 seconds** for its tag. **The toolgun's screen**, drawn as polygons, moved some
  sixty pixels at their edges. **The flush after loading** called a function that Garry's Mod does not have.
- **A dance's files read a few milliseconds a tick** made a slow computer slower with every frame, up to 1.09 s.
- **A cache of characters that the user may not read** would have stopped the game for over two minutes when one is
  deleted, a quarter of a second for each file. Now one is waited for in ten seconds, not each.
- **In the renderer:** a division by zero for a vertex stream without a stride (only native code can cause it), geometry
  blocks asked from the driver on the game's thread, a returning character loaded whole in the frame that drew it (100 to
  700 ms), a pass that stopped running when the driver refused a compiled version, and the pass timer destroyed after the
  device.

## What is not proven

- **Mirrors and portals with the compiled options.** The room with gm_construct's mirror showed brick in the test copy.
  The indirect light is not bit-identical with these options (ADR 0527).
- **One computer:** RTX 5090, the public build's engine, Windows 11. Not run in a game: AMD and Intel cards, cards with 8
  GB, VR, a server with several players, a start without RTX with the new natives. The x86-64 beta's engine had one short
  session.
- **Whole sessions** of a player, and frame times over a session with ten characters, against the released package on a
  quiet machine.
- **The rule for cards below 15 GiB** ran in a test program only.
- **The renderer's light table** when a game's lights are on: that a light added twice in a frame changes nothing was read
  in the code, not compared (ADR 0526). The package's defaults ignore those lights.
- **The frame of gm_dark_forest** was 0.07 to 0.23 ms longer with the new micromaps in all three pairs, for no reason that
  was found.
- **What one sees when a shared draw loses its history** the first time a piece of clothing is taken off: photographed one
  to three frames later, no more than the change itself.
- **One frame of 361 ms** in the first evening with the night sky image read in the background, 6.3 s after its last file,
  while Windows was giving memory back after a shortage. No other cause is known.
- **179 of 619 pieces of broken glass stayed awake for minutes** in one session (`lua-w6`); in another all 635 were at
  rest within seven seconds. Ten RTX lights with bodies of their own were placed just then in the first. Not followed up.

## What is left

- **The game's own loading of large pictures**, the longest stop of a first spawn now. The strips, their fault corrected
  and every texture they give compared, are on `claude/turbo-w-load-strips`; they need a review and a session with real
  spawns.
- **The first use of a texture by any add-on's Lua** costs 1 to 2 ms of a frame on a calm machine and some 11 on a busy
  one (1.4 MB), wherever it is called from.
- **Three more parts of our Lua that ask for materials in the middle of a frame** around a first spawn:
  `nativeloader_effect_categories`, `nativeloader_mmd_alpha` and `RemixCategoryManager_ChromeDrain`, eight calls of 6 to
  10 ms in `load-t4`. They could move to the end of a frame like the others.
- **The PBR of small opaque pictures** may come and go: the renderer hashes a byte that the game leaves unset (RESEARCH).
  151 of 535 characters have such a picture. The released package has this too.
- **The light helpers of a map** cost 1.2 to 2.3 ms a frame on one with 1,000 lights. A way to let those of steady lights
  rest is built and not for this round: the renderer's part on the fork's `claude/turbo-lua-rt`, the rest on
  `claude/turbo-lights`. Its record has the number 0528.
- **The last blit of every frame** reads a picture without a barrier for transfers, in the released renderer too
  (`createImageResource`, `rtx_resources.cpp:108`). It could show as stale tiles on an AMD card. Probably two flags; not
  tried.
- **The corrected test of the thread pool** is on the fork's `claude/main-0162-next` (`6317746b2`), not in patch 0155. It
  changes no byte of the renderer and belongs in the next export.
- **The texture test** (`out/lab/stream`) checks every texture path of the renderer in half a minute without the game,
  also under the validation layer. It should move to `tools/qa`.
- **RTXDI's light samples weighed by a quick estimate**, on the fork's `claude/turbo-gpu-near`: the average stays right,
  the noise may change. Not measured.
- **A decoder in the natives that is an exact twin of the game's**, for the time it would save.
- **A top-level structure built for trace speed**, one line: 9.4 % faster rays offline on gm_construct. Its session did
  not get its turn.
- **150 MB of heap for each new character**, and about 1 GB that the graphics driver keeps in the process.
- **Render targets that may not be needed**, about 260 MB at 3840x2160 (the mem lane's appendix, read from the code, not
  verified).
- **A second copy of a moving mesh's structure** would cure the brightness of everything that moves without ray
  reconstruction.
- **Other add-ons' long-running coroutines** can still produce the unsafe store of ADR 0521; only a change to LuaJIT in
  memory would close that.
- **The opaque flag for cards without micromaps**, where every stop of a ray costs more.
- **Vertex streams without a stride**, which only foreign native code could send: the published renderer keeps its hold on
  such a buffer and reads past it. A correction exists on the fork's `claude/turbo-cpu` and was not taken.
