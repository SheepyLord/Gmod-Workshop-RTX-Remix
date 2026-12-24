# 0525. Mesh uploads on the transfer queue, and merged structures found by name

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** Runtime patches ([runtime/README.md](../../runtime/README.md)). Package only, no loader change.
- **Extends** [0294](0294-merged-acceleration-structures-are-reused-when-unchanged.md) (the second half).

## Context

- **Uploads.** An imported character is skinned on the processor, so all its vertices cross the bus in every frame, 4 to 8
  MB for 131,000 of them. They were copied on the graphics queue, one `vkCmdCopyBuffer` a draw, and nothing else runs
  there meanwhile. No barrier lies between the copies and joining them into one command gains nothing; the cost is the
  bytes.
- **Merged structures.** Reusing merged acceleration structures (ADR 0294) compares every instance with what was built, in
  every pass. On a map with 2,110 instances that took 1.3 ms a frame of the command thread, most of it waiting for memory:
  a hash map of all instances filled anew, options read for each instance, cache misses one after the other.

## Decision

1. **The copies go to the device's transfer queue** (`rtx.uploadGeometryAsync`, on). DXVK's command lists already have a
   command buffer for it, submit it before the graphics part and let that wait for its semaphore; buffer uploads have used
   it all along. `DxvkContext::copyMappedBufferAsync` records into it and hands the buffer over with a queue family
   release and acquire.
2. **The destination must not be in use**, so a deforming mesh gets other memory of the same buffer for each update: the
   frame before may still read the old one as previous positions.
3. **A list with 256 KB or more of such copies is submitted before the frame's ray tracing is recorded**, so that they run
   while the graphics queue still works on the frame before.
4. **It falls back to the graphics queue** without a transfer queue of its own, for a source that is not mapped or has a
   pending GPU write, for vertices that need converting, for changed meshes that are skinned on the GPU, and for ranges
   that are not whole words.
5. **An instance holds the name of its cached bucket** (`RtInstance::getMergedBucketId`). The low 16 bits of a name are
   its place in a small table, the rest counts up, so a name is never given twice and a stale one finds nothing. The
   options are read once a pass, and the loops ask the processor for the cache lines of the next instances ahead; these
   requests never fault and change no result. A bucket is restored only while its instances hold its name.

## Consequences

- **At 3840x2160, the card to itself, the option switched within one launch** (`geo-up4k`, four windows of 5 s each; "±"
  is half the range of equal windows):

  | | Off | On |
  |---|---:|---:|
  | one character: the card's labelled work | 12.674 ±0.136 ms | 12.159 ±0.100 |
  | one character: frame | 13.31 ±0.60 | 13.08 ±0.59, inside the spread |
  | four characters: the card's labelled work | 14.742 ±0.451 | 12.588 ±0.171 |
  | four characters: frame | 17.07 ±1.03 | 15.95 ±0.53 |

  Frames without uploads pay nothing. The frame gains less than the card because the processor limits part of these
  frames.
- **8.8 MB more video memory** for a 131,000-vertex character: a deforming mesh keeps up to four copies of its vertices
  instead of two.
- **The same bytes:** 27,930 uploaded buffers read back in the game before the frame's first build, and 50,302 in a test
  that writes buffers several times in a frame: 0 differ, also with the queue layouts of other cards forced. The fork's
  `test_async_copy` checks the order on a real device and fails when the copies come late.
- **Vulkan's validation layer reports one new message**, WRITE_AFTER_WRITE between two of these copies: 259 times in 250
  frames of a test with skinned and changing meshes, never with the released renderer. It is not a fault. The earlier copy
  is at least four frames old in all 259 cases, and a buffer's memory is used again only after the processor has waited
  for the frame that last used it. That wait is for a fence of the graphics queue, and the layer does not follow it to the
  transfer queue.
- **Merged structures:** 0.768 ±0.019 instead of 1.312 ±0.043 ms a frame of the command thread on gm_csgoagency at
  1920x1080. The frame stays as long there, because on a quiet machine the game's own thread sets it. What is restored and
  what is rebuilt stays the same, checked against the old map in 4,988,119 lookups.
- Not tested: a card of another maker, and one with 8 GB.

## Alternatives considered

- **One copy command with all regions:** no gain measured.
- **Writing from the processor straight into mapped video memory:** 0.21 against 0.23 ms for 4.73 MB, but on the thread
  that is often the limit, and only where that memory can be mapped.
- **Building settled merged structures again for trace speed:** 0.09 of 11.5 ms on gm_construct and nothing on
  gm_csgoagency, for 250 lines. Dropped.
- **Rebuilding a character's structure in every frame** instead of refitting it: 0.35 to 0.53 ms more, and no pass that
  traces gets faster.
