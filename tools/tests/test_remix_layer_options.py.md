# test_remix_layer_options.py

Tests [remix_layer_options.py](../remix_layer_options.py.md), the runtime build's check that every key of the package's
Remix layers is an option the runtime declares (R2,
[ADR 0447](../../docs/decisions/0447-classic-options-no-runtime-reads.md)). Each test makes a small runtime tree in a
temporary folder (under `out\tmp` when it exists) with each form of declaration the runtime source uses: the macros'
own `#define` lines, plain `RTX_OPTION`, `RTX_OPTION_FLAG`, `RTX_OPTION_ENV` with adjacent literals and
`RTX_OPTION_ARGS` calls, the Moon's `"rtx.atmosphere.moon" #N` family invoked twice, a category given by a named
constant in another header, the NUMOS settings file, the weather presets' pasted names, a dynamic namespace and two
`getOption` settings. Some tests add files of their own to it.

- `test_every_form_of_declaration_is_read`: each form gives its full name; the macros' parameters give none, and only
  the two invoked moons exist.
- `test_declared_keys_pass`: a layer of declared keys, a dynamic one among them, exits 0.
- `test_a_key_no_runtime_option_names_fails_with_its_line`: `rtx.tonemap.finalizeWithACES` (a classic key), a third
  moon and a key spelt with another case are each named with their line, and the command exits 1.
- `test_names_the_source_cannot_list_are_unchecked_not_failed`: weather-preset keys, and NUMOS keys in a tree without
  the library's clone, are reported as unchecked, exit 0.
- `test_a_declaration_in_a_comment_or_a_disabled_block_is_none`: an option behind `//`, inside `/* */`, on the line a
  comment's last backslash carries on to, under `#if 0`, and a `getOption` in a comment are all undeclared, exit 1.
- `test_a_disabled_block_ends_at_its_own_endif`: what follows a nested `#endif` inside `#if 0` is still left out, the
  `#else` or `#elif` of `#if 0` is not, the `#else` of `#if 1` is; a build's own condition counts as compiled in, and an
  `#if 0` inside a raw string is no directive.
- `test_comments_and_strings_do_not_hide_a_live_declaration`: comments between an option's arguments or after its name,
  comment marks and quotes in strings and characters, and digit separators hide nothing; each option is reported at its
  live line, not at an earlier commented-out copy, and a commented-out category constant is not taken for the live one.
- `test_the_enhanced_skys_settings_are_read_from_the_librarys_table`: with the NUMOS clone's table, its settings and its
  moons' are declared; a deprecated setting (named as such with the table's line), an invented name, a misspelt one and a
  moon too many are not. A runtime that does not register the table has none of them.
- `test_a_table_this_cannot_read_whole_leaves_its_names_unchecked`: a row in a form this does not know gives a note and
  leaves the unknown names unchecked instead of stopping the build.
- `test_folders_linked_into_the_source_are_not_read`: a junction below `src` (a symbolic link elsewhere than Windows) is
  not followed.
- `test_every_layer_of_the_folder_is_checked_by_default`: every `*.conf` of `--layers`, nothing else.
- `test_list_prints_names_only_and_says_the_rest_beside_them`: `--list` prints exactly the names; the count, the dynamic
  prefix and the unchecked ones go to the error output.
- `test_every_runtime_build_runs_the_check_before_compiling`: `runtime\build_runtime.ps1` runs the check on its tree
  before Meson compiles and before `-Verify` returns, and stops when it fails.
- `test_what_is_not_a_runtime_tree_or_a_layer_is_refused`: a folder without `rtx_option.h`, a missing conf file and a
  tree whose only declaration is in a comment exit 2.

From `tools`, run `python -m unittest tests.test_remix_layer_options`. It needs no compiler or runtime checkout and
touches no game, network or install. Exit codes are unittest's.
