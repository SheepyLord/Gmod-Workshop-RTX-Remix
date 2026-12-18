# 0423. The runtime ships RTX IO 7 so Windows 10 can load it

- Status: Accepted (2026-12-18); supersedes point 6 of [ADR 0420](0420-the-runtime-merges-upstream-main-of-2026-12-17.md)
  for `rtxio.dll` only
- Context: players' reports after the uploads of 2026-12-17 and 2026-12-18

## Context

Players reported that from 2026-12-18 RTX no longer started: the main menu showed the loader's RTX Remix diagnostics
panel and nothing of RTX, Alt+X did nothing, and deleting, resubscribing, older loaders and both Garry's Mod branches
changed nothing.

The upload of 2026-12-18 (00:16 UTC) carried the runtime merged with NVIDIA's dxvk-remix `main` of 2026-12-17
(ADR 0420), and with it, as ADR 0420 decided in point 6, RTX IO 0.6.39557084's `rtxio.dll` (NVIDIA bumped RTX IO from
packman version `7` on 2026-12-02). That `rtxio.dll` statically imports Windows 11's I/O ring functions from
`kernel32.dll` (`CreateIoRing`, `SubmitIoRing`, `CloseIoRing`, `PopIoRingCompletion`, `BuildIoRingReadFile`,
`BuildIoRingRegisterBuffers`, `QueryIoRingCapabilities`; Microsoft: "Minimum supported client: Windows Build 22000").
The runtime's `d3d9.dll` links `rtxio.dll` statically. On Windows 10 neither loads: the loader's `LoadLibraryExW` of
the runtime fails with error 127 and the start continues without RTX. Every check of the merge ran on Windows 11.

RTX IO 7's `rtxio.dll`, which the package shipped from 2026-10-29 to 2026-12-17, exports the ten functions the new
`d3d9.dll` imports. Both versions report RTX IO 0.6; 0.6.39557084's header only drops RTX IO 7's encryption method,
description and function, which the runtime never uses, and the Vulkan header is the same. The runtime calls RTX IO
only when `rtx.io.enabled` is on, and the package's classic defaults set it off.

## Decision

1. **The runtime part ships RTX IO 7's `rtxio.dll`** (packman `rtx-remix-rtxio` `7`, SHA-256
   `5f9dfce56bdf92c8ea5210f0eea17d29565a18a004a69070cc300d1e48e54409`) beside the merged `d3d9.dll`, until NVIDIA's
   RTX IO loads on Windows 10. Nothing else of ADR 0420 changes.
2. **The package build refuses a native file that Windows 10 cannot load.** `tools/windows_imports.py` reads each
   `.dll` and `.exe` of the combined package (static and delay-load imports); `package_workshop.py` stops on a static
   import of a function Microsoft documents for Windows 11 only and reports a delay-loaded one. Every local package
   build and upload passes through it, and GitHub's package workflow too.
3. **GitHub's package workflow keeps the packaged `rtxio.dll`** (`--keep-packaged runtime/files/rtxio.dll`): its
   runtime build fetches RTX IO 0.6.39557084 with the fork's sources. `tools/inputs.py unpack` takes a file
   `--keep-packaged` names from `packages/` even when the build provides it; until now the option only excused a
   file the build lacked, and a provided one won.

## Consequences

- Windows 10 players get RTX again with the next update; nothing changes on Windows 11.
- RTX IO stays usable for a player who switches it on: RTX IO 7 is the library every earlier runtime used.
- A runtime build that brings a Windows 11-only library back fails at packaging, naming the file and its functions,
  instead of reaching players. The list of Windows 11-only functions is Microsoft's documentation's, extended by hand.
- The loader's start without RTX after a failed runtime load shows nothing on the main menu's diagnostics panel; the
  reason is only in the loader's log and `status.json`. Showing it there would be a loader change.
