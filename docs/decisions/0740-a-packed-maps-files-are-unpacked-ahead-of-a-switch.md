# 0740. A packed map's files are unpacked ahead of a switch

- **Status** Proposed 2026-12-30.
- **Scope** The engine guard (`read_ahead.cpp`), package only.
- **Goes with** [0634](0634-textures-stay-through-a-switch.md): what a switch reads again.

## Context

A switch between RTX and Source has the engine make all materials again. The same reload drops the vertex and mesh files
of every model and reads them once more, for both renderers need meshes of their own. On most maps the game stands still
for less than a second.

A map can hold its files compressed. The file system then unpacks a file whole for every read of it, on the thread that
asks, at about 100 MB a second. gm_frutiger_aero has 750 models, and there the game stood still for 9 to 13 seconds at
each switch. The main thread unpacked for 6 seconds on the way to RTX and for 7 on the way to Source, where 23 normal maps
are read as well, each of them twice ([measurements](../RESEARCH.md#what-a-switch-reads-from-a-packed-map-30-december-2026)).

## Decision

While the reload of a switch runs, a few threads unpack the map's files a little ahead of the engine.

1. **Through the archive's read function.** For the length of one reload the guard takes its place in the table of the
   class. An engine's read of a file that lies ready gets a copy, one that is being unpacked waits for it, and any other
   goes the engine's way. The threads read with the file system's own functions, so the engine's code does the unpacking.
   What they get counts only when it came from the same place in the same archive.
2. **In the engine's order.** Models come by name, the vertices before the mesh, and the props' light from the last prop
   to the first. Of the mesh files only the sort that the engine reads is unpacked. Which textures only one renderer uses
   nobody can know, but their names tell: when the engine asks for one that ends with `_normal.vtf`, the others with that
   ending follow.
3. **Little lies ready.** A sixteenth of the free memory, at least 64 and at most 192 MB. A file goes as soon as the engine
   has it or passes it over. The threads, up to twelve and never more than half of the processors, end 1.5 seconds after
   the last question. Then the archive has its own function again and nothing is left.
4. **Only where the archive is recognised:** its class, its twelve functions and 54 bytes of the read function. The
   public, the dev and the x86-64 build have the same bytes but for two offsets. Otherwise a switch reads as before and the
   console says why.
5. **Only packed files.** A map that holds its files as they are is read as before. No list is made and no thread starts.
6. **`-nl_no_read_ahead`** is the old way, for comparisons.

## Alternatives considered

- **Keeping the unpacked files** from the map's start to the next switch: 884 MB on this map, whether anybody switches or
  not.
- **Keeping the engine from dropping them.** The model cache may hold 64 MB in all, and the vertices of this map are 474
  MB, so most are gone long before a switch. The mesh files are never kept, and each renderer's meshes are made from them.
- **The load accelerator** also sits in the file system, but below it, at the reads of files on the disk. What it sees is
  still packed.
- **The file system's own queue** (`AsyncRead`) and its list of files in memory: the queue has one thread, and a file that
  is not ready yet cannot be waited for in the list.
- **Remembering what the last switch read:** the first switch would stay slow, and the names do as well.

## Consequences

gm_frutiger_aero, public build, 1920x1080. The longest time that the picture stood still in a switch:

| | before | with this record |
|---|---:|---:|
| to Source, the first time on a map | 13.5 s | 5.9 s |
| to Source later | 11.2 to 11.8 s | 3.8 to 4.0 s |
| to RTX | 9.1 to 9.5 s | 3.6 to 4.0 s |

- Most of what is left on this map was the light of its 3,204 props.
  [0741](0741-a-switch-computes-no-light-of-props-in-advance.md) goes on from here, and has the twenty round trips.
- gm_construct and gm_csgoagency hold no packed file. Nothing of this runs there.
- The first map load of such a map is as slow as before. The same threads could shorten it.
- A switch keeps up to twelve processors busy for about a second on such a map.
