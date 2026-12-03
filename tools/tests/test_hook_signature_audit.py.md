# test_hook_signature_audit.py

These tests generate C++ declarations and miniature 64-bit PE images with executable sections, unwind information,
interface-name markers and MSVC RTTI. All game data in the tests is synthetic. [Audit tool](../qa/hook_signature_audit.py.md)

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
| `test_selected_table_and_module_are_audited_for_each_line` | Reads the X and classic arrays from a header, checks each selected entry in the second DLL folder and catches a conflicting line or ambiguous interface marker |
| `test_inactive_branches_and_unreached_fallback` | Selects the brace-delimited line guard and recognizes a fallback made redundant by a successful primary entry scan |
| `test_working_detour_fallback_and_exhausted_candidates` | A fallback can supply the one live detour when the primary is absent. If the fallback also lands inside a function, the audit returns one failure with both candidate diagnoses |
| `test_duplicate_overlapping_matches_and_unlisted_detour_fail` | Overlapping hits count separately and a detour with no unwind entry fails the strict check |
| `test_a_chained_unwind_fragment_is_not_a_detour_entry` | An exception-table record marked as a chained fragment cannot establish a detour entry |
| `test_culling_fallback_expected_bytes_and_incomplete_group` | Uses the correct part table, validates a fallback within its offset radius and rejects the entire group after a missing or overlapping part |
| `test_primary_vtable_slot_prologue_and_scanned_target` | Distinguishes the primary table, validates a wildcard prologue only at its slot and rejects a unique scan landing on a different method |

The tests remove their fixtures on completion. They use a configured temporary directory inside the repository's
`out` folder when available, falling back to `out/tmp`. Exit 0 means all tests passed.

The Water regression checks each line's exact material slot, refuses a changed getter, rejects a matching appender or runner elsewhere when the active context points elsewhere.
