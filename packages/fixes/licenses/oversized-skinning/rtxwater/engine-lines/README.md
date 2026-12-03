# RTX Water on both engine lines

The package builds the Version 4 native Water source at `b5c194ec8db59b714f01de197cbe7601949d2d0d`.
Apply the recorded Lua input patch first. Its `source/rtx_water` tree is `7e707d242c863224814a29a0d3e838cbe295d579`.
Next apply [rtxwater-engine-lines.patch](rtxwater-engine-lines.patch) on the fixes' ADR 0309 tree. The new
Water tree is `dba324fac9f27bf82985313123c096454b6894a3`. The fixes' package licence covers these files.

| Complete changed file under `source/rtx_water` | Role |
|---|---|
| `engine_open.cpp`, `engine_open.h` | Shared by Water and RTXDebug. Select the engine from the SDK cvar version and verify the two live factory registrations and material vtable before initialization. The implementation includes ADR 0309's engine_line.h and live_vtable.h. |
| `premake_project.lua` | Names the second DLL, adds the shared source and supplies the selected SDK. |
| `rtxwater.cpp` | Publishes the Lua API after verification, checks the render queue before use and resolves texture paths with ADR 0309's game_root.h. |
| `queue_arena.h`, `surface_limits.h`, `matrix_input.h` | Validate the live queue, bounded surface construction and inline VMatrix representation. |
| `wavesim.cpp`, `wavesim.h` | Bound ghost preparation and carry shapes and settings to a completed replacement. |
| `test/review_test.cpp` | Offline limits, queue transactions and transform checks. |
| `build.bat`, `README.md` | Direct developers to the supported package build. |
| `water_queue.h` | Recorded method slots and byte patterns for the queue layout. The offline audit reads this file too. |

The package builder's `rtxwater` and `rtxwater-classic` targets compile the recorded sources for each line. Each build uses
the fixes client's same-line SDK, toolchain and verified sources. The original upstream batch shortcut predates the
shared SDK check. Use the package builder for this patch. [Build instructions](../../../../../../tools/ci/build_modules.ps1.md)

## Engine interfaces

The cvar versions are VEngineCvar007 and VEngineCvar004. Both material-system factories register VMaterialSystem080.
The table starts and ends in the loaded materialsystem image and contains 151 or 147 consecutive callable entries.
Replaced callable entries in that table are permitted. Water validates the actual GetRenderContext body at its slot
before the first call. A future engine with an unfamiliar getter or queue layout leaves Water on its Lua meshes.

| Evidence in materialsystem.dll | X | Public and dev |
|---|---|---|
| CMaterialSystem::GetRenderContext | Slot 102, TLS with the immediate context at this + 0x24c0 | Slot 98, TLS at this + 0x24c8 and the immediate context at this + 0x24d0 |
| CMatRenderContext::GetCallQueue | Slot 145 returns null | Same |
| CMatQueuedRenderContext::GetCallQueue | Slot 145 returns this + 0x2b0 | Same |
| Appender | Slot 195 passes its queue to the appender, whose matching body starts at +57 | Slot 3 passes its queue to a tail-called appender with the matching body at +4 |
| Queue runner | Slot 195 calls the runner, with dispatch/reset at +192 | Slot 195 calls the runner, with dispatch/reset at +214 |

The queue head is at +0, tail at +8 and its stack cursor at +0x10. Nodes occupy 16 bytes, with next at +0 and functor
at +8. The cursor advances inside a 16 MiB arena starting at +0x18. The runner calls functor slot 3, then resets the
tail, stack and head. The native check recognizes both context modes on each flush and checks the appender and runner
before using a queued context. Mesh creation and destruction use the Remix C API and its persistent instance exports.
Water meshes use the Remix API. Body placements use the client-produced Lua matrix layout below. The Lua fallback uses the game's mesh API.

Only KERNEL32 is statically imported. The module looks up CreateInterface in vstdlib and materialsystem, and the
Remix entry points in the loaded d3d9. The installed module supplies the texture root on either executable layout.
The reviewed DLL and code-section identities are in [builds.json](builds.json).

## Surface and retirement limits

The adapter offers at most 128 planes, 4,096 faces, 50,000 input vertices and 8,192 distinct 64-unit tiles. Earlier
Lua forwarded all water faces on the map, with no surface-wide maximum. The recorded field scene had 3,204 tiles. A synthetic rectangle of that size passed the two linked builds. The highest native ripple preset asks for 100,000 draw vertices per update. The Source SDK gives
65,536 map vertices and a world coordinate bound of 16,384. Draw vertices and input vertices measure different work.

Native headroom is 192 planes, 6,144 faces, 75,000 input vertices, 128 vertices per face, 12,288 tiles, 49,152
candidate tile visits, 32 pieces per tile and 196,608 clipped vertices. Coordinates must be finite and within
±65,536 before tiling. Each replacement has budgets of 8 Mi clipping edge/vertex tests, 32 Mi mask edge tests and
64 Mi ghost-search probes. Raw table reads, geometry, flat mesh buffers and a fresh simulation are prepared
outside the worker-state mutex. The commit obtains the replacement renderer handles and reserves retirement space
before exchanging the surface. It preserves cached shapes/settings and discards stale worker requests.

Before moving jobs, Water validates the queue's writable allocation, alignment, ordered in-arena links, head,
terminal tail and capacity. On refusal the adapter selects Lua meshes and retries retirement independently on
verified draw contexts. Unsubmitted material changes are cancelled. Submitted material and mesh handles retire
after their required frames. A later Lua state can resume that work with native drawing disabled.

## Matrix producer

On each inspected client, GetBoneMatrix and GetWorldTransformMatrix lead through the same matrix-push wrapper to
the producer used by GetTransposed. It passes tag 29, allocates 80 bytes through NewUserdata and copies four
16-byte rows at +16. The data pointer is at +0 and the tag at +8. SetField uses four-byte elements and 16-byte
rows. GetTranslation reads payload offsets 12, 28 and 44. Water checks size, tag and the inline pointer and copies
the first three rows. The non-symmetric translated test maps (1,2,3,1) to (33,21,66). The producer RVAs are
0x130640 on older X, 0x132570 on current X, 0x12e840 on public and 0x130f90 on dev. Game sessions remain pending.
