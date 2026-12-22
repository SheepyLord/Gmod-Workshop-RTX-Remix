# test_runtime_mod_paths.py

Checks runtime patch 0150 ([ADR 0455](../../docs/decisions/0455-a-mods-files-name-no-other-computer.md)): a Remix mod's
USD files name no other computer and no device, a text option is one line, and four counts have bounds.

- `test_the_path_rule_compiled_from_the_whole_series` compiles the rule and its cases with MSVC, as they stand after every
  patch, and runs them. Skipped without the Build Tools.
- `test_usd_asks_the_runtimes_resolver`: the resolver asks the rule before it looks for or opens a file, and it is
  registered before the plugins.
- `test_the_package_ships_the_plugin_that_names_it`: `packages/runtime` holds the `plugInfo.json` the patch names. Without
  it USD keeps its own resolver.
- `test_the_lookups_beside_usd_ask_the_same_rule`: an unresolved texture path, and the sublayers' folders and packages.
- `test_a_text_option_is_one_line` (the parser and the settings file's writer) and
  `test_the_counts_scripts_may_set_have_an_end` read the options' code.
- `test_no_later_patch_drops_them` reads the whole series.

The runtime's own `test_mod_resolver` opens a stage with such paths through USD (0.4 s; without the resolver it fails after
25 s, since Windows looks for the computer). It runs in the fork's build, not here. From `tools`, run
`python -m unittest tests.test_runtime_mod_paths`. Exit 0 means all checks passed. [Patch reader](runtime_patch_text.py.md)
