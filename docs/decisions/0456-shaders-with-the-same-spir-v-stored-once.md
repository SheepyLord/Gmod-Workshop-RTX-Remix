# 0456. Shaders with the same SPIR-V stored once in `d3d9.dll`

- **Status** Accepted 2026-12-21, in the round the user asked for that day ("Review and merge all items, and also review
  the repo's current state"). A finding of that review.
- **Scope** Runtime patch 0151. Package only, no loader change.

## Context

- `d3d9.dll` had grown from 419 MB on 2026-11-14 to 642 MB, 96 % of it compiled shaders. Every player keeps it three times:
  in the Workshop item, in the installed version and in the previous version kept for a way back.
- Many variants of a shader compile to the same SPIR-V, because the axis they differ in changes nothing there: 228 of 728
  shaders repeated another one's bytes, 101 MB. Microsoft's linker does not fold constant data, with `/OPT:ICF` or
  without.
- The runtime already gave such variants one shader object after loading them.

## Decision

The build script that writes a shader's header names the array after the SHA-256 of its contents and makes it an inline
variable; the shader's own name refers to it. A file that includes the same contents twice keeps one copy, and the linker
keeps one across files.

**Rejected:** a step after the shader build that groups equal files and rewrites the repeats. It needs an order, and an
incremental build could leave a header that refers to contents that have changed. With names made from the contents, each
header depends on its own shader alone.

**Left for the user:** the review names larger savings that take something away or change how the runtime loads its
shaders: variants that no setting of the package chooses (about 380 MB before this patch), compressed shaders, the
developer-only `nvngx_dlssnr.dll`, smaller textures for Half-Life 2's pickups, one map's remaster in every player's
package. None of them is part of this decision.

## Consequences

- `d3d9.dll` is 101 MB smaller, and so is each of a player's three copies. A first download loses about 16 MB, because
  Steam's compression had already found part of the repeats.
- Nothing that runs has changed: read from both DLLs' machine code and symbols, all 727 shader names in use give the same
  bytes.
- `scripts-common/shader_xxd.py` is NVIDIA's file. After a merge of their `main`, the fork's `test_shader_header_sharing`
  and the gate test say whether the change is still there.
