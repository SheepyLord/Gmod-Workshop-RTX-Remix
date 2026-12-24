# 0526. The frame's threads on a busy processor, and what the renderer does for each draw

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** Runtime patches ([runtime/README.md](../../runtime/README.md)). Package only, no loader change.
- **Extends** [0280](0280-a-buffer-lock-waits-for-its-own-frame.md) and
  [0293](0293-less-runtime-work-per-draw-on-the-render-thread.md).

## Context

- **On a processor that other programs keep busy** the renderer's command thread waited up to 8.7 ms for a geometry worker
  that had no core. The waiting thread polled, and idle workers polled for a millisecond after each task.
- **On gm_csgoagency, some 3,200 draws a frame**, the renderer's Direct3D 9 front end took 5.1 of the 15.9 ms that the
  game's render thread worked, 2.2 microseconds a draw. Much of it was reference counting, the option mutex, one command
  per draw for a counter, and lights that the default settings ignore.
- **For each part of a moving character** the vertices went to the card twice, once for ray tracing and once for a raster
  draw that never came: 68 copies a frame for one character.

## Decision

**The frame's threads**

1. A thread that needs a result runs queued tasks itself, oldest first, and sleeps on the result only when its task
   already runs elsewhere.
2. Idle geometry workers poll for 100 instead of 1,000 microseconds before they sleep.
3. The command stream, both submission threads, the geometry workers and frame generation's two threads run one step above
   normal priority (`rtx.raiseFrameThreads`, on). None of them polls for long, each sleeps when the frame has no work for
   it, so others are delayed by no more than the frame's own work. With fewer than 8 logical processors nothing is raised,
   because these threads alone could fill such a computer. The game's own threads keep their priority.
4. Frame generation's pacer waits on a timer and spins only for the last millisecond.
5. A task publishes its result as the last write to its slot. A worker that lost its core right after publishing cleared
   the slot afterwards, when it could already belong to a new task, which then called address 0.

**A draw's way through the front end.** Each of these keeps the result and changes the way to it:

6. Vertex and index streams are bound in the command stream only before a draw that rasterizes. The raster copy of a
   completely rewritten managed vertex buffer waits until a raster draw needs it; a partial write, a GPU write and a lock
   without a dirty update take the bytes first.
7. A draw's textures are looked up in the category sets once, its options are read without the mutex, it borrows the bound
   streams instead of holding them, and its geometry hashes come back without references. Which mod answers for a hash is
   remembered until a mod's tables change.
8. Hashes and bounds are found in one pass over the vertices, and what the hashes need of a static index buffer is read
   once. A superseded entry of the geometry cache goes with the next draw of the rewritten mesh, not after 600 frames.
9. Lights that the game sets again for every model are sent and added once a frame. A draw's texture is counted together
   with the draw. The unused bones of a palette are shared between the copies of a draw. The system cursor is set when the
   menu needs it. The next slots of the draw queue and of the geometry tasks are fetched ahead.

## Consequences

- **A full processor**, all changes of the first part switched off and on in turn within one launch, an empty scene at
  1920x1080, three windows each (`cpu-busy1`):

  | ms | Off: mean / p99 / worst | On |
  |---|---:|---:|
  | the command thread waits for a geometry worker | 0.14 / 3.33 / 8.7 | 0.02 / 0.18 / 0.8 |
  | from the Present call to the end of the command thread's frame | 3.59 / 13.66 / 21.7 | 3.11 / 6.95 / 9.1 |
  | how much the time between two presents changes from one frame to the next | 2.56 / 12.33 / 19.9 | 2.36 / 9.69 / 11.3 |

  Nearly all of the difference comes from the one pair of windows in which the processor was really full; in the other two
  both settings are alike. With one character the difference is small and mixed.
- **A draw costs the game's thread about 40 % less:** 1.60 to 1.90 microseconds before and 0.84 to 1.22 after, in a
  program that sends 3,000 draws a frame through the real `d3d9.dll`, three runs each on a busy machine. The command
  thread gave no clear answer there.
- **The same draws:** a digest of every draw as the scene receives it (hashes, bounds, vertex and index bytes, material,
  transforms, bones, lights, categories) is the same for 810,000 regular and 532,898 random draws. The same comparison
  finds two faults put in on purpose. The scene side has unit tests against plain searches. No pictures of the game were
  compared by this part.
- **The weakest point is the lights of point 9.** That adding a light twice in a frame changes nothing rests on reading
  `LightManager::addLight` and on the table's revision, not on a test of the scene's light table. The package's defaults
  ignore the game's lights, so it matters only when a player or a map turns them on.
- The race of point 5 is in NVIDIA's renderer too. The game's pool has 16,384 slots, so a worker would have to be away for
  thousands of tasks: very unlikely, and it is not claimed to explain any crash seen.
- The present metering of RTX 50 cards does not use the pacer, so point 4 matters for other cards only.
- **The gate:** `tools/tests/test_runtime_remix_workers.py` holds the workers' polling time in the patch text; it is 100
  microseconds now. `util_frame_thread.h` is a header alone because that test compiles `src/util` by itself.

## Alternatives considered

- **More workers:** they need cores that are not free.
- **Time-critical priority, or raising the game's own threads:** the first could hold up the whole computer, the second
  are the game's, and there is no number for it.
- **Waiting on an event while the draw queue is full:** the queue (6,144 entries) was never full in any window.
