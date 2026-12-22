# test_inputs.py

Tests for [`inputs.py`](../inputs.py.md), on synthetic parts in `out\tmp\test-inputs-*` (removed
afterwards), and one check of the real `packages\`.

```powershell
python tools\tests\test_inputs.py
```

| Test | Checks |
|---|---|
| `test_plain_and_xz_and_the_index` | CRLF Lua stays plain and byte-identical; a binary, a text over 1 MiB and a non-UTF-8 text go to `.xz`; the index's sizes, SHA-256s, times, stored size and oid, and origins (the source and its git repository by `<repo>`, the rest of the path kept); `verify --deep` passes; unchanged sources are not stored again |
| `test_unpack_restores_bytes_and_times_and_removes_stale_files` | `unpack` writes every file with its bytes and recorded time, deletes a stale file and its empty folder, and writes nothing the second time |
| `test_extract_writes_one_folder_of_a_part_without_its_prefix` | R16: `extract` writes a folder's files (plain and xz) without the prefix, with their times, reads no other stored file (an LFS pointer elsewhere does not matter), and refuses a prefix without `/` or one that names no file |
| `test_a_build_overlay_replaces_the_stored_binaries_without_reading_them` | R16: with `overlay`, a binary comes from the build folder although its stored file is only an LFS pointer; the rest is unpacked as usual; without the overlay that pointer stops `unpack` |
| `test_with_an_overlay_every_native_binary_must_come_from_the_build` | R16: a `.dll` the overlay lacks stops `unpack`, unless `keep_packaged` names it (the file, or its folder ending in `/`) |
| `test_a_kept_file_comes_from_packages_even_when_the_build_provides_it` | ADR 0423: a file `keep_packaged` names is taken from `packages/` although the overlay has it (GitHub's runtime build fetches an `rtxio.dll` Windows 10 cannot load) |
| `test_an_overlay_file_the_index_does_not_list_is_refused` | R16: a build never adds files to a part |
| `test_unpack_refuses_content_that_does_not_match` | A changed stored file stops `unpack`, and nothing half-written is left |
| `test_unpack_rewrites_a_change_that_kept_the_size_and_time` | R3-003: an unpacked file edited to the same length and given back its time is rewritten |
| `test_unpack_refuses_links_and_junctions` | R3-006: a junction at a part's folder, and one further down, stop `unpack` before it writes; the junction's target keeps its file |
| `test_import_stores_a_change_that_kept_the_size_and_time` | R3-007: a source changed to the same length and time is stored again |
| `test_verify_finds_missing_extra_and_changed_files` | A missing `.xz`, an unindexed file and a changed plain file are reported; a `README.md` beside the index is not |
| `test_lfs_pointers_verify_by_oid_and_cannot_be_unpacked` | A Git LFS pointer with the right oid and size verifies; `unpack` asks for `git lfs pull`; a pointer to other content is reported |
| `test_import_from_an_inventory_maps_roots_and_prunes` | Inventory sources land under their roots; the packager's own rows and a source in this repository are skipped; a source in no root is an error; `--prune` removes what a re-import no longer brings; a source whose SHA-256 is not the inventory's is refused (R3-007) |
| `test_single_files_and_refused_paths` | `--file` targets; `..`, `//`, drive letters, backslashes, a leading `/` and a part document's name are refused; paths that differ only in case are refused; a part name cannot leave `packages\` |
| `test_names_windows_reads_as_other_files_are_refused` | Review R19, F-09: import refuses a path part ending in a dot or a space, a device name (`NUL`, `com1.dll`, `aux.txt`), an 8.3 short name and characters Windows refuses, before it stores anything; `~gmod_topbr` stays allowed. A hand-edited index with `x.dll` and `x.dll.`, with two paths that differ only in case, or with a path and the same path plus `.xz` is reported by `verify` and stops `unpack`, `extract` and `import`. A new path that differs only in case from an indexed one is refused and the stored file is left as it was |
| `test_an_index_that_cannot_be_read_stops_an_import` | An import into a part whose `files.json` is not JSON fails and leaves the file as it is, instead of replacing it with a new index |
| `test_places_are_written_with_placeholders` | AGENTS.md rule 10, with made-up folders: below the main checkout, a worktree inside it, the folder of checkouts and the user's profile, each placeholder with the rest of the path as written (slashes and case kept, whole folder names compared: `checkout-old` is not below `checkout`); a Steam library from `steamapps` on; another drive's git checkout as `<source checkout>`; anything else as `<local>` and its name; a placeholder or a relative path as it is. An origin URL stays, a local folder or `file:` URL is made portable |
| `test_an_import_names_where_its_sources_lay_by_placeholder` | A folder and a single file (by a relative path) imported from a fresh git checkout whose origin is a local folder: source, repository and origin URL all begin with `<repo>`, the index holds no drive path, and the changed, uncommitted file is recorded as changed (a relative `--file` source was recorded as unchanged before 2026-12-17) |
| `test_an_older_index_is_written_with_placeholders` | `origins --fix`: `local_origins` names the six local places of an index an older import wrote; `portable_origins` rewrites exactly those (a source in another drive's checkout as `<source checkout>`, a `file:` origin URL and a `file:` source, which `check_repo.py` also refuses, by placeholder), leaves every other field, origin and file entry alone, and finds nothing the second time |
| `test_the_command_line_starts_in_isolated_mode` | `python -I tools/inputs.py` starts, as GitHub's package workflow and `ci/build_hotloader.ps1` run it: from 2026-12-02 to 2026-12-21 its helper `recipe_inputs.py` was not found that way |
| `test_the_repository_packages_verify` | Every committed part matches its index, the new name checks included. CI checks out without LFS content, so there the `.xz` files are pointers, checked by oid |

**Exit:** 0 when all pass.
