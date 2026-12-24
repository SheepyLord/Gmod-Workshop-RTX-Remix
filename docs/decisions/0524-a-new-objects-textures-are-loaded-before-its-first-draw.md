# 0524. A new object's textures are loaded before its first draw

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** Runtime patches ([runtime/README.md](../../runtime/README.md)). Package only, no loader change.
- **Extends** [0103](0103-material-preloads-load-at-their-first-draw.md); the rule that a preload is whole at its
  material's first draw stays. Also [0284](0284-night-sky-images-are-not-held-by-day.md), whose four slightly long frames
  at dusk go.

## Context

- ADR 0103 loads a material's preloaded textures at the material's first draw, all of them in that frame, because a
  character must never appear untextured or blurry, and a pack of thousands of textures must cost nothing until something
  draws them.
- Both hold, but the frame paid for it: the command thread opened and read the files one after the other, the game's
  thread hashed the game's own textures, and the frame's commands copied both. The user saw one frozen frame of 170 to 430
  ms for each new character.
- The game itself fills a character's textures one to four seconds before that frame. Nothing used the time.
- **The night sky image** had the same fault once an evening. Its four layers, 45 to 90 MB each, are let go by day
  ([0284](0284-night-sky-images-are-not-held-by-day.md)) and were read again as the Sun set, one file a frame, on the
  thread that records the frame.

## Decision

The work begins when the game has filled a texture, and the first draw takes over what is there.

1. **A texture is filled when every level has been written from its first row to its last**, in one piece or in strips of
   full width. A thread then works out its hash, with the same function over the same bytes as the first draw did. A write
   drops the hash, and nobody waits for one that is not finished.
2. **With the hash the render thread finds the replacement as a draw would.** The material's preloads are read before
   everything else in the queue, by up to four threads. The worker copies them into their images on the graphics card's
   transfer queue, and a frame only takes finished images over.
3. **During play the game's own texture is copied into its image on the transfer queue too**, from the CPU copy it keeps
   anyway. Not while a map loads: most of what is filled then is never drawn.
4. **What is missing at the first draw is read in that frame**, as before, but by the render thread and up to three
   helpers together. It waits at most 30 ms for what the worker has in hand. So nothing ever appears without its textures.
5. **What is loaded ahead stays small:** within half of the texture budget and half of the free memory above twice the
   budget's margin, 1 GiB of replacements and 2 GiB of game textures at most. What nothing draws within a minute goes
   again.
6. **The worker holds no lock that a frame needs while it reads**, and gives way to other threads only inside a plain file
   read that nobody waits for. No submission to the transfer queue is larger than 16 MB, because a frame's vertices use
   the same queue ([0525](0525-mesh-uploads-on-the-transfer-queue.md)).
7. **After a map change the preloads of all materials wait for a first draw again.** Textures that gave way because memory
   was short come back as before: soft for some frames, loaded in the background.
8. **The sampler feedback is decoded only for textures that have been drawn.** Of 44,627 textures the installed packs
   name, 44,511 were idle, and every frame walked them all. A replacement's levels go to the card in one copy, large
   levels are read straight into the staging memory, and both texture threads start only after everything they use exists.
9. **The night sky image is read before it can be seen** (`rtx.atmosphere.starMapReadInBackground`, on). A thread of its
   own reads one file after the other, from the same height of the Sun as before (2 degrees; the image can be seen from
   1.1 degrees below the horizon), and copies it on the transfer queue. A frame only takes a finished layer over. Once the
   image can be seen, after a jump of the clock or a start at night, the frame waits for what is missing, as before. A
   read that nobody needs any more ends at its next megabyte.

Four more options, each with an environment variable that switches it off: `rtx.texturemanager.useTransferQueue`
(`DXVK_TEXTURES_TRANSFER_QUEUE`, which keeps every texture off that queue, the game's own and the night sky's too),
`hashBeforeFirstDraw` (`DXVK_TEXTURES_HASH_EARLY`), `prefetchReplacements` (`DXVK_TEXTURES_PREFETCH`),
`uploadBeforeFirstDraw` (`DXVK_TEXTURES_UPLOAD_EARLY`). The `[RTX Preload]` log line says what a first draw still had to
read (`read_now_bytes`), what it waited for (`waited_ms`) and what is loaded ahead (`ahead_bytes`).

## Consequences

- **What the frame of the first draw does**, with characters of 260 to 555 MB of replacement textures in a full copy of a
  large installation: the released renderer read 265 to 528 MB in that frame (165 to 725 ms on the command thread), this
  one read nothing in three of three spawns with everything on; the game's own textures (480 to 999 MB) were hashed and
  copied before it too. The machine was busy in every session, so the length of whole frames says little; a quiet pair is
  in the [round's report](../handover/turbo-report.md).
- **The fallback**, with loading ahead switched off: 347 MB read in the frame of the first draw in 106 ms by four threads.
  The released renderer needed 441 ms for the same character in another session.
- **Every frame:** the streaming pass takes under 0.2 ms in all but one of 293 recorded frames instead of a median of 0.48
  ms and 2.2 ms at most.
- **Nightfall** at 3840x2160 on a busy computer (`night2`, two dusks each way in one launch): the four frames that read
  the image took 222, 105, 123 and 82 ms the first time and 53, 28, 47 and 27 the second; now the longest frame there
  takes 14 to 15 ms, and all four layers are there 0.15 s after the first. Pictures of four hours of the dusk differ with
  and without no more than two without. One frame of 361 ms fell into the first dusk with the new way, 6.3 s after the
  last file, while Windows was giving memory back after a shortage; no other cause is known.
- **No wrong byte, no missing level:** images read back from the card hold their texture's own bytes (142 in the game, 298
  in a test program), the hashes equal a fresh calculation (330), and none of 5,776 frames drew a preload that was not
  whole. The test program had no wrong byte in the cases the game sessions did not reach either: a draw in the frame after
  the fill, no transfer queue, everything switched off, textures in `.usdz` archives (ADR
  [0340](0340-textures-in-usdz-archives.md)).
- **Vulkan's validation layer**, with its checks of synchronisation, shows the same messages in the same numbers for this
  renderer and the released one over the texture test. None is about a texture or the transfer queue.
- No head start for a replacement whose mod finishes loading after the game has filled the texture, for a texture the game
  fills only partly, and for a surface that comes back after its textures gave way. `rtx.io.enabled` (off in the package)
  keeps the old way.
- Only an NVIDIA card was tested. Copying images on the transfer queue is what DXVK's Direct3D 11 side has done for years
  on every maker's cards, but this renderer had not done it before.

## Alternatives considered

- **Holding a new object back for some frames:** it would hide a stall that no longer exists, and could show a hole.
- **Loading the replacements of every texture a map loads, whatever is drawn:** too much memory.
- **One lock for all assets, as before:** a frame could wait for a thread of the lowest priority that gets no processor.
