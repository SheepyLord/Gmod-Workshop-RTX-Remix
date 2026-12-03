# Classic Windows x64 import definitions

These are sorted export names and code/data attributes from the public Windows x64 Garry's Mod build 25375506, sampled on 2026-12-02. The lists contain no executable code or ordinal bindings. The build generates import archives locally with MSVC Library Manager. Game DLLs are unnecessary on the CI runner.

| Public provider | SHA-256 of the game DLL | Definition | Functions | Data |
|---|---|---|---:|---:|
| tier0.dll | `16ac71a68caf770c02fb0789f52706ba5c08cfe6f5f350301b3eb6a55d606040` | [tier0.def](tier0.def) | 387 | 16 |
| vstdlib.dll | `5072f0613079ea85b189dd4b8518479c10273994061f4e09ab185203ea47efd1` | [vstdlib.def](vstdlib.def) | 45 | 4 |

Run `python tools/ci/classic_exports.py --game <public-game-root> --out <scratch-folder>` to regenerate the two definitions from the files in `bin/win64`. Review their differences, verify the dev provider names and update `garrysmod_common_classic.import_libraries` in the pins when accepting an update. The sampled dev vstdlib omits the unused public export `Coroutine_Test`. [Generator](../classic_exports.py.md) · [Pins](../pins.json) · [Verification](../../tests/test_classic_exports.py.md)
