# hook_signature_audit.py

Checks the RTX fixes' engine-private code locations against a 64-bit Garry's Mod installation. Run it after a game update or a change to a locator. A lighting detour once matched the second instruction of its function. Its trampoline skipped the register save at the entry. [ADR 0291](../../docs/decisions/0291-the-fixes-client-module-is-built-with-optimisation.md)

```powershell
python tools/qa/hook_signature_audit.py --source <patched-fixes-source> --game <game-root> [--line X|classic] [--json]
```

| Argument | Meaning |
|---|---|
| `--source` | The fixes module's patched `source` directory |
| `--game` | The audit reads DLLs from `bin/win64`, then `garrysmod/bin/win64` for DLLs such as the classic client's |
| `--line` | Asserts the expected line. Choose `X` for the x86-64 beta and `classic` for either public or dev |
| `--json` | Includes selected byte strings, locator attempts, match and target RVAs, vtable slots, group status and findings |

## Source convention

The presence of `engine_line.h` enables the line-aware audit. It identifies the game by the single recognized NUL-terminated interface name in `vstdlib.dll`, `VEngineCvar007` on X or `VEngineCvar004` on classic. A conflicting explicit line exits with an error. The module independently checks the running factories and the material-system vtable at open.

- Declare shared signatures as named `const char NAME[]` or `constexpr char NAME[]` arrays. Adjacent literals concatenate. Use unique `<stem>X[]` and `<stem>Classic[]` names for a pair, and pass the selected alias to the scan. For example, `constexpr auto Mesh = EngineLine::Select(Sites::MeshX, Sites::MeshClassic);`. The first operand is X and the second is classic. The same selector accepts integer slots and patch offsets. A brace-delimited `if constexpr (EngineLine::IsClassic)` or its negation can guard a line-only scan.
- Direct calls name a module handle acquired by `GetModuleHandle` and a byte array. The audit follows `ScanFunctionEntry`, `ScanUniqueSignature`, `ScanSign`, named aliases and the legacy wildcard scanner. `Setup_Hook` identifies detoured results. An entry scan conditionally assigned to the same function variable a second time is its fallback.
- In `culling_sites.h`, declare `Locator X[]`, `Locator Classic[]` and `Locator Shared[]`. Each aggregate gives the patch name, DLL, part, locator description, named signature, signed offset, search radius, expected bytes and replacement bytes in that order. Consecutive alternatives for a part keep their declaration order. Every distinct part must succeed. The audit reports the chosen locator, match RVA, target RVA and original bytes.
- For the three file-system gates, `expected<Method>Prologue` selects its source arrays. `GET_SEARCH_PATH_VTABLE_INDEX`, `OPENEX_VTABLE_INDEX` and `ASYNC_READ_MULTIPLE_CREDIT_ALLOC_VTABLE_INDEX` select the matching slots. `mdlCacheFlushAllSlot` selects the flush signature's slot cross-check. `blendIndicesTypeOffset` selects the byte that must hold the D3DCOLOR declaration type.

The reader handles these source forms and the x64 branches of `#ifdef` and `#ifndef` for `WIN64` and `_WIN64`. When changing how C++ expresses a new locator, extend its parser and synthetic tests together. [Audit tests](../tests/test_hook_signature_audit.py.md)

## Checks and output

1. The unique scanner and PatchManager search executable PE sections, including overlapping matches. A legacy `ScanSign` also searches the other file-backed sections and image headers, and advances one byte per question mark. A scan target must be executable. A detour or entry-checked call requires its own x64 exception-table entry. A chained unwind fragment fails this check. A plain data lookup or byte patch can fall inside a function. An unlisted leaf getter can supply a byte patch.
2. Culling locators validate expected bytes at the selected signed offset and within the declared radius. Classic-specific locators require one raw match. X retains its older fallback rule of a single validated target. An unresolved or overlapping part prevents the complete group from resolving.
3. For an indexed file-system method the audit follows x64 MSVC RTTI to the primary `CFileSystem_Stdio` table, selects the slot, checks its executable target, matches the selected prefix there, and checks the unwind entry. It also compares the independent flush scan with the selected slot of `CMDLCache`. The blend-indices check reads the patch byte at the line's offset.
4. A detour with fallbacks counts as one live site. The first candidate at a unique, verified entry carries the detour label and RVA. Rejected earlier candidates name the selected fallback. If every candidate fails, the finding lists each reason. Inactive rows also identify scans in the two old initializer paths in `culling_fixes.cpp` and `model_draw_hook.cpp`. Enabling a call through either singleton accessor brings its scans into the live results. The audit does not execute code, follow runtime COM device pointers or observe rendering.

Without a line-aware source or an explicit line, the tool retains its earlier first-match report. In that mode an unchecked mid-function detour is a problem. A missing match or a fallback refused by the module's entry guard is a note. In the December 2026 PoC audit the eighteen-patch source had one such mid-function detour. The nineteen-patch source resolved the corrected entry and refused the older fallback.

Both the source and game are read only. Text and JSON go to standard output. Exit 0 means all applicable checks passed, 1 means the report contains a finding, and 2 means the inputs, selected line or source declarations could not be read.

## Water render queue

Pass the patched Water source directory containing water_queue.h to audit it alone. A fixes source tree containing
that header includes the Water checks automatically. The auditor reads the same arrays as the DLL and compares the
material getter and both render-context getters at their actual RTTI slots. The appender and runner must match the callees of the active queued context. The audit checks the call-site bytes, the signed displacement and the selected body offset. A missing getter, appender or runner reports a finding.
