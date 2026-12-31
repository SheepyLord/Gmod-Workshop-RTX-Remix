# texpack

A small program that packs DDS textures into a `.usdz` archive for the RTX runtime
([ADR 0750](../../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md), runtime patch 0265).
[`pack_textures.py`](../pack_textures.py.md) runs it when the RTX package is built.

```powershell
out\build\texpack\texpack.exe pack <list> <archive> [--jobs N]     # each line of the list: <name in the archive> TAB <DDS file>
out\build\texpack\texpack.exe verify <archive> <list>              # unpacks every texture and compares it with its file
out\build\texpack\texpack.exe unpack <archive> <folder>            # gives the DDS files back
```

| File | Purpose |
|---|---|
| `texpack.cpp` | The program: the layout of a DDS file, packing on several threads, the archive, the check and the way back |
| `CMakeLists.txt` | A project of its own. A line in the root file would make every packaged module's record stale (`tools/ci/pins.json`) |
| [`build.ps1`](build.ps1.md) | Builds it into `out\build\texpack` |

It links [`third_party/zstd`](../../third_party/zstd/README.md) and nothing of the loader.

## The archive

A zip file without ZIP64. First a small USD layer, stored, as USD asks of a `.usdz`. Then each texture as a member of method 93
(Zstandard), which other zip programs unpack too. A member's data is a run of Zstandard frames, level 19:

1. the DDS header, 128 or 148 bytes;
2. each level of 64 KiB or more, in frames of at most 4 MiB;
3. all smaller levels in one frame.

So a level can be unpacked alone. The member's directory entry has an extra field `NL` (0x4C4E), little endian:

| Bytes | Content |
|---|---|
| 1 | 1, the version |
| 1 | bytes of the DDS header |
| 2 | number of frames |
| 4 | bytes of the tail |
| 8 | where the first frame lies in the archive |
| 32 | SHA-256 of the DDS file |
| 8 each | a frame's packed bytes, its bytes |
| | the DDS header |
| | the tail: the five smallest levels, when they take at most 4 KiB |

From the directory alone the renderer makes a texture and uploads its smallest levels.

**Left out**, with the reason in the answer: what the renderer reads only from loose files (cube maps, arrays, volumes), formats that no
Remix mod uses, and files whose levels are not exactly the file. The caller keeps them as they are.

**Proof:** `pack` writes `<archive>.partial`, reads it back as any zip program would, compares every texture with its file byte by byte,
and only then gives it its name. The same files and the same Zstandard give the same bytes.

**Output:** one line of JSON. **Exit:** 0 done; 1 something does not come back, cannot be read or cannot be written; 2 wrong arguments.
Tests: [`test_pack_textures.py`](../tests/test_pack_textures.py.md), and
[`test_runtime_packed_textures.py`](../tests/test_runtime_packed_textures.py.md) with the renderer's own reader.
