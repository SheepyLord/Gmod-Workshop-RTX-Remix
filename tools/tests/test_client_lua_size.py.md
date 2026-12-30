# test_client_lua_size.py

[ADR 0418](../../docs/decisions/0418-client-lua-files-stay-under-garrys-mods-64-kb-limit.md): every Lua file the RTX
package's add-ons may send to a client stays under Garry's Mod's 64 KB limit on a compressed client Lua file.

A server sends client Lua LZMA-compressed and refuses a file over 64 KB compressed ("Refusing to send file ..., its too
large! (<n> KB, 64KB max)" in its console). A player who has the same file runs their own copy; a player whose copy
differs from the server's (another version of the package) gets an entry without data, and its `include` fails.

```powershell
cd tools
python -m unittest discover -s tests -p "test_client_lua_size.py" -v
```

The normal `tools\test.ps1` runs it. No game or network is needed, LuaJIT for one test; about three seconds.

| Test | What it checks |
|---|---|
| `test_every_client_lua_file_fits` | Every `.lua` file under `lua/` that `packages/*/files.json` indexes, and those of the companion, the glass, fire and smoke, the load accelerator and VR add-ons, except server-only ones (`sv_` files and `autorun/server/`): compressed with LZMA1 and a 64 KiB dictionary (what Garry's Mod uses: within 3.4 % of its sizes on the host, never larger), at most 61,440 bytes. A file of at most 60,416 bytes needs no compression to know it fits. Fails with the files to split |
| `test_the_companion_translations_parts_fit` | The parts [`companion_i18n.py`](../companion_i18n.py.md) builds from the real catalogs (`build_parts`): one or more for each language and each language's add-on catalog, each within the limit |
| `test_the_parts_hold_the_whole_table` | With made-up tables of long entries: parts of at most `PART_TEXT` bytes under lower-case names, each naming its language, every entry in exactly one part of its language, a language without entries one empty part, the add-on parts' flag and licence line |
| `test_the_reader_puts_the_whole_table_back_together` | LuaJIT (skipped without it): the real `nativeloader/i18n_parts.lua` over the parts `build` wrote from the real catalogs, with `file.Find` and `include` mocked, gives the same table as the whole `i18n_data.lua`, Chinese included (its codes have capitals the file names do not) |
| `test_the_build_writes_the_parts_beside_the_whole_table` | `build` writes `i18n_data.lua` and the folder `i18n_data` beside it, and removes a part an earlier build left there |

Inputs: `packages/*/files.json` and the files they index, `companion/nativeloader/lua`, `glass/addon/lua`, `fluid/addon/lua`,
`fs_accel/addon/lua`, `vr/addon/lua`, `companion/i18n`. Writes only a temporary folder under `out\` (removed).
