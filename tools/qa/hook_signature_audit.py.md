# hook_signature_audit.py

Says where the RTX fixes' byte signatures land in a game build, and whether a detour placed there starts at a
function's entry. Written after one did not
([ADR 0291](../../docs/decisions/0291-the-fixes-client-module-is-built-with-optimisation.md)): the signature of
`R_StudioSetupSkinAndLighting` matched five bytes into the function, so the original, called through the trampoline,
came back with a wrong RBX. Run it after a Garry's Mod update, or after a signature changes.

```powershell
python tools\qa\hook_signature_audit.py --source <patched fixes source folder> --game <game root> [--json]
```

| Argument | Meaning |
|---|---|
| `--source` | The fixes' patched `source` folder. `tools\ci\build_modules.ps1 -Only fixes` leaves one at `<Work>\fixes\source` |
| `--game` | A Garry's Mod root; its `bin\win64` DLLs are read |
| `--json` | The rows, problems and notes as JSON instead of text |

## What it does

1. Reads every array of hex bytes and `?` (`static const char NAME[] = "48 89 ..."`, a header's
   `inline constexpr char NAME[]`, and another name given by `constexpr auto& X = Namespace::NAME`) as an x64 build
   sees the sources: comments are dropped and only the `_WIN64`/`WIN64` branch of a conditional is read.
2. For each array, finds the `ScanSign(module, NAME, ...)` and `ScanFunctionEntry(module, NAME, ...)` calls: the
   module's DLL from its `GetModuleHandle` (the first name the game has; a fallback name may follow), and whether the
   scan's result is handed to `Setup_Hook`, that is, takes a detour. An array no scan names is looked for in every DLL
   the sources name.
3. Finds the signature in the DLL's executable sections and places its first match, the one the module uses, with the
   DLL's exception table (`.pdata`): a function's begin address, inside a function, or no unwind data there (a leaf
   function, which the table does not list).

It prints one line per use, `detour` or `scan`, with `*` when the scan is a `ScanFunctionEntry`, which makes the same
check in the game and refuses a match inside a function (the fixes' nineteenth patch). Then the notes and problems:

- **Problem**: a detour's signature, scanned with `ScanSign`, matches inside a function. The detour would leave part
  of the function's prologue out of the trampoline.
- **Note**: a detour's or checked scan's signature matches nothing, the game has no such module, or a checked scan
  matches inside a function and the module refuses it. In each case that scan gives the module nothing in this game
  build: no detour is installed from it.

A plain scan that is not a detour may match inside a function: memory patches and reads do.

**Inputs:** the source folder and the game's DLLs, read only. **Side effects:** none. **Exit codes:** 0 no problem;
1 a problem; 2 bad arguments. Tests: [test_hook_signature_audit.py](../tests/test_hook_signature_audit.py.md).

Checked 2026-12-01 against the PoC (PatchVersion 2026.04.29):

- the eighteen-patch source: 25 signature uses, one problem (`R_StudioSetupSkinAndLighting_sign`, 5 bytes inside its
  function), one note (`recursiveWorldNodeSig` matches nothing in `engine.dll`);
- the nineteen-patch source: 26 uses, no problem, three notes (the two world-node signatures match nothing; the
  earlier lighting signature matches inside the function and the module refuses it, having found the entry with the
  new one).
