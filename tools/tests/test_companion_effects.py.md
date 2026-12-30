# test_companion_effects.py

The page **New effects** of the RTX Remix tab (`companion/nativeloader/lua/autorun/client/nativeloader_effects.lua`), run under
LuaJIT by [`companion_effects_harness.lua`](companion_effects_harness.lua.md). Needs LuaJIT, else the scenarios are skipped.

The page borrows its names and explanations from the water page, the Glass settings, the page about fire and smoke and the character library, so that both places
always use the same words. The other tests check that every borrowed text is in those catalogs, in all languages.

`python -m unittest tools.tests.test_companion_effects`, or as part of `tools\test.ps1`.
