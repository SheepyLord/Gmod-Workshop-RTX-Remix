# test_fixes_optimised_build.py

Checks that the RTX fixes' client module is built with optimisation
([ADR 0291](../../docs/decisions/0291-the-fixes-client-module-is-built-with-optimisation.md)): the recipe, and the
module the package carries.

```powershell
python -m unittest discover -s tools\tests -p test_fixes_optimised_build.py
```

| Test | What it checks |
|---|---|
| `test_the_pins_name_the_optimised_configuration` | `fixes.client_build` in [`pins.json`](../ci/pins.json) says `Release` and names a property sheet that exists under `packages/fixes/licenses/oversized-skinning/`, the folder shipped as the module's source |
| `test_the_sheet_adds_symbols_and_leaves_code_generation_alone` | The sheet applies to `Release\|x64`, asks for a program database, a full PDB and link-time code generation, names the PDB by file name only (`/PDBALTPATH:%_PDB%`), and sets nothing about optimisation, the run-time library, exceptions, floating point or definitions |
| `test_the_build_script_builds_the_client_module_that_way` | [`build_modules.ps1`](../ci/build_modules.ps1.md) takes the configuration and the sheet from the pins for the client module only, no longer names `ReleaseWithSymbols`, and keeps the PDB under its work folder |
| `test_the_cache_key_covers_the_sheet` | [`cache_key.py modules`](../ci/cache_key.py.md) hashes the sheet |
| `test_the_packaged_module_is_an_optimised_build` | `packages/fixes/modules/gmcl_RTXFixesBinary_win64.dll.xz` holds an image whose debug directory carries the linker's mark of link-time code generation and names its PDB without a folder. Skipped when the file is a Git LFS pointer |
| `test_the_debug_directory_reader_refuses_other_files` | The test's own PE reader raises on a file that is not a 64-bit image |

**Inputs:** tracked files only. **Side effects:** none. **Exit:** 0 when all pass.
