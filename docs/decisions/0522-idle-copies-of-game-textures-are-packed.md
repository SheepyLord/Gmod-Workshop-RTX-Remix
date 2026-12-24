# 0522. Idle copies of game textures are packed

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** Runtime patches ([runtime/README.md](../../runtime/README.md)). Package only, no loader change.
- **Extends** [0100](0100-one-copy-and-idle-release-of-game-textures.md) and
  [0283](0283-idle-game-textures-are-released-below-the-budget-too.md); goes with
  [0518](0518-memory-lies-by-how-long-it-stays.md).

## Context

- Source keeps the CPU copy of every texture until the map changes. Imported characters bring uncompressed textures of up
  to 85 MB; ten of them left 5.5 GB of copies, and a session of the user's own ended with 3.9 GB.
- Dropping a copy whose image is on the card (`releaseManagedHostCopies`) frees little, because most copies belong to
  textures nothing draws, and it makes a lock or an eviction read the data back from the card. That is why the memory
  profile for large computers keeps it off.

## Decision

1. **A copy that nobody locked or uploaded for 20 seconds is packed** with the LZ4 the runtime already ships (the USD
   libraries'), in blocks of 128 KB, each block unpacked and compared at once. A block that differs or saves less than a
   sixteenth is stored as it was.
2. **One thread packs**, 1.5 ms at a time. It has the lowest priority only while it computes, never while it holds a lock,
   and nothing waits for it.
3. **Block compressed textures are not packed:** they save little, and a walk through a map draws many of them for the
   first time.
4. **On cards from 15 GiB the copy stays packed when the image goes** after five minutes without a draw. On smaller ones
   it is made plain in the background first, so no frame has to unpack it.
5. **With less than an eighth of the computer's memory or commit left everything is packed.**
6. **An upload of a packed copy is unpacked by up to six threads while the frame goes on;** the thread that submits the
   commands waits for them. A lock unpacks at once, and after each such lock that texture waits four times as long before
   it is packed again.
7. **Both of a texture's hashes are taken from the same bytes when it is packed**, so it keeps its name.

`d3d9.packManagedHostCopySeconds` (20 for Garry's Mod, 0 turns it off) needs no loader release and does not follow the
loader's `releaseManagedHostCopies` line.

## Consequences

- In a session with ten characters one after the other 5,548 MB of copies became 827 MB (`mem-all1`). That session packed
  everything, block compressed textures too, by a test switch. The rule above leaves those plain, 640 MB in another
  session, so expect about half a gigabyte less of a saving.
- With the images of those ten characters gone, the game's private memory was 18,112 MB with the copies made plain and
  13,737 MB with them packed, in the same session and with the same switch.
- **What a frame pays:** a character of 340 MB that comes back after its images went has one frame of 34 ms instead of 29
  (three returns each, one launch, nothing else running). A lock of a packed texture waits for its unpacking (12 ms for 64
  MB, seen once, at a map change).
- **The same pixels and hashes** as the released renderer's in a program that draws and reads back 12 formats and sizes:
  packed with the images gone, rewritten in part, packed again, after a device reset, with the memory short. In the game
  4.6 GB of textures were loaded again with the hashes they had.
- Keeping the images themselves was measured and is off (`d3d9.managedTextureIdleKeepMiB`, 0): the two long frames of a
  character that comes back, 80 and 63 ms, are as long when every image is still there; only one other frame is 10 ms
  shorter, for up to 2 GB.
- The rule for cards below 15 GiB ran in that program, not in a game.

## Alternatives considered

- **Replacement textures that go for their age:** the frame that draws them again took 134 to 725 ms for 113 to 528 MB on
  a busy computer. They still go only when video memory is short, and come back in the background, as before.
- **Not uploading game textures that a replacement covers:** only 459 of the 4,281 MB drawn by the ten characters have a
  replacement with an albedo of its own.
