# test_hook_signature_audit.py

Unit tests of [`tools/qa/hook_signature_audit.py`](../qa/hook_signature_audit.py.md). They build a minimal 64-bit PE
file and a small C++ source in a scratch folder; no game file is read.

```powershell
python -m unittest discover -s tools\tests -p test_hook_signature_audit.py
```

| Test | What it checks |
|---|---|
| `test_an_image_places_a_match` | A signature's matches in the executable section, and a match at a function's begin address, five bytes into it, at its end address and in a leaf without unwind data |
| `test_only_a_64_bit_image_is_read` | A file that is not a PE32+ image raises |
| `test_an_image_without_an_exception_table_lists_nothing` | Without the table every address is "unlisted" |
| `test_the_sources_x64_signatures_and_their_uses` | The x64 branch's arrays are read (adjacent string literals joined, the 32-bit branch and other strings left out), each with the modules its scan names and whether its match takes a detour |
| `test_comments_and_other_builds_are_left_out` | Comments are dropped, strings kept, and only `_WIN64`/`WIN64` conditions decide a branch |
| `test_the_audit_names_the_detour_inside_a_function` | The detour whose signature matches five bytes into a function is the one problem; a module the game does not have is a note |
| `test_a_scan_the_module_checks_itself_is_never_a_problem` | Arrays defined in a header and used through another name are read; a `ScanFunctionEntry` whose signature matches inside a function is a note (the module refuses it), and the same scans through `ScanSign` are a problem |
| `test_a_detour_whose_signature_matches_nothing_is_a_note` | No match is a note, not a problem |
| `test_exit_codes` | 1 with a detour inside a function (text and `--json`), 0 without, 2 for a missing folder |

**Inputs:** none outside the scratch folder (`out\tmp` when it exists). **Side effects:** none. **Exit:** 0 when all pass.
