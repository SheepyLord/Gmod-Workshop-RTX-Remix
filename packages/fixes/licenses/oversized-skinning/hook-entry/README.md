# Signature detours start at the function entry

[hook-entry.patch](hook-entry.patch) is the nineteenth native patch to the GPL-2.0 RTX fixes.
It follows [bind-cache](../bind-cache/README.md), whose `source` tree is
`20a723043ba050ec75ff73268869721ca35da128`. The nineteen patches produce
`aacbae120bdb5207050bad7e4214f91b38ae8394`; the twentieth, [bind-pins](../bind-pins/README.md), follows it.
[CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING)

In PatchVersion 2026.04.29, the first instruction of `R_StudioSetupSkinAndLighting` saves RBX
to `[rsp+18h]`. The longer signature matches once in the PoC's `studiorender.dll`, at RVA
`0x40A0`. The earlier signature matches at `0x40A5`. Both addresses belong to the unwind
record beginning at `0x40A0`. Installing the detour at the second instruction left the save out
of the trampoline, so the engine's epilogue restored RBX from an unwritten slot. The optimised
detour then passed that value to `StudioDrawPolicy::BoneCount`.

## Complete files

| File | Change |
|---|---|
| [hook_entry.h](source/hook_entry.h) | Holds both x64 signatures and the SDK-free address check. A match at the recorded begin is accepted. A match inside the function is refused. A leaf without unwind data is eligible. The shorter lighting signature requires a recorded begin. |
| [e_utils.h](source/e_utils.h) and [e_utils.cpp](source/e_utils.cpp) | Declare and implement `ScanFunctionEntry`. On x64 it asks `RtlLookupFunctionEntry` for the match and adds the function's begin RVA to the returned image base. For an interior match it names the hook and address in one warning and returns null to the caller's existing missing-signature branch. |
| [prop_fixes.cpp](source/prop_fixes.cpp) | Tries the full lighting signature first, then the earlier one if needed. Also checks the dynamic-mesh entry. The trampoline now includes the engine's initial RBX save. |
| [HardwareSkinningHooks.cpp](source/HardwareSkinningHooks.cpp) | Checks the single-mesh, hardware-skin group, final render, flexed-mesh and eyeball targets before using their addresses. |
| [culling_fixes.cpp](source/culling_fixes.cpp) | Checks the recursive world-node hook and its NoCull callee, the visibility leaf, both cull-box hooks and `CM_BoxVisible`. |
| [modelload_fixes.cpp](source/modelload_fixes.cpp) | Checks the queued loader's `AddJob` hook and the directly called MDL-cache flush. The filesystem methods still use their vtable prologue checks. |
| [hook_entry_test.cpp](tests/hook_entry_test.cpp) | Exercises the recorded begin, the five-byte interior offset, a leaf, the strict fallback and the exact relationship between the two production signatures. |

## Built module

The optimised `Release` DLL is 1,843,712 bytes, SHA-256
`b29fe79b293d60f40ddec19cf83205ecc255eca7aeee70fd0dec3dbe58a2dee6`.
The matching full PDB is 24,236,032 bytes, SHA-256
`773df29e801681dd4d2d45a415872150d6b1c44918030f091fb7e5b4573efd3a`.
It is not part of the package; a rebuild at the recorded paths gives one that describes this code.
[Build settings and symbols](../optimised-build/README.md)

In `dumpbin /disasm` with that PDB, the detour puts `_this` in RBX at RVA `0xEE2A1`
(`mov rbx,rcx`), calls the trampoline at `0xEE31C` (`call r10`), then supplies `_this` to
`StudioDrawPolicy::BoneCount` at `0xEE348` (`mov rcx,rbx`, followed by the call at `0xEE34B`).
The [offline test](../../../../../tools/tests/test_hook_entry.py.md) checks the complete files
against the diff and compiles the regression with MSVC.
