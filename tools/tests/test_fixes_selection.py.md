# test_fixes_selection.py

From `tools`, run `python -m unittest discover -s tests -p test_fixes_selection.py -v`. It runs the [LuaJIT harness](fixes_selection_harness.lua.md) using the same interpreter discovery as the leftovers tests. An unavailable LuaJIT skips the run. Exit zero indicates a pass or skip. The test uses the shipped Lua files without a game or native module.

The mock filesystem supplies the classic or X DLL location independently of the branch string, including the observed public-game value. The test checks the retry, the single diagnostic on two mismatches and the error that reaches the caller. A source check also covers all three packaged native entry points and rejects renewed use of Lua’s branch identifier there.

`test_the_64_bit_game_is_told_by_its_architecture` reads every Lua file of the RTX fixes' `remixbinary` add-on and fails on a test of GMod's `BRANCH` for the 64-bit game: `BRANCH` says "unknown" on the public branch, where it turned the Lights pages, ToPBR and the API flashlight off ([ADR 0329](../../docs/decisions/0329-the-rtx-fixes-tell-the-64-bit-game-by-its-architecture.md)). Only `cl_rtx_settings.lua`'s one-time reset of the light updaters names the branch.

`test_get_texture_retries_a_transient_nil` (LuaJIT) runs the block of `cl_rtx.lua` between `NATIVELOADER-GETTEXTURE-RETRY` and its end marker alone, against a stand-in `IMaterial` whose `GetTexture` misses a set number of calls: one or two misses still give the texture, three give nil, a hit costs one call, a material without the texture answers nil after three calls, and loading the block twice wraps once ([ADR 0332](../../docs/decisions/0332-a-transient-gettexture-nil-is-asked-again.md)). It writes and removes `out/tmp/get_texture_retry_harness.lua`.
