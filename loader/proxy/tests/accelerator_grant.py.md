# accelerator_grant.py

Runs one proxy and synthetic game layout against a generated schema-1 development package. CTest supplies the host, proxy, fake runtime directory, filesystem fixture directory, scratch directory and optional main-route launcher. Use `ctest -R nl_accelerator_grant_ --output-on-failure` in the Release build directory.

It compares ANSI and wide add-on and marker listings with the start’s report. Cases include opt-out, config opt-in (a `-nortx` in the launch options is no switch: that start stays an RTX start), a failed runtime, same-size Lua and DLL edits with restored timestamps, an extra Lua file, another runtime owner, a concurrent loader-off game and a stale marker. Files are confined to a temporary directory under the repository’s `out`. The script kills its own held synthetic process, removes its fixtures, and returns zero on success. A stale marker nobody holds must be gone after the loader's next start (review finding M-3).

With `--integrated` (CTest `nl_accelerator_grant_lua_bin` and `_main`) the proxy is a test build whose capability list
is the one integration registers ([`fixture_capabilities.cpp`](README.md)). The start's report must then name
`accelerator-without-rtx` and `processor-set`, and the real `status.json` with the start's own answer for the grant's
search goes through the add-on's real autorun under [`load_accel_harness.lua`](../../../tools/tests/load_accel_harness.lua.md):
the module loads for the granted start and not for the opted-out start, a stale report and marker, or a search left
unanswered. Without LuaJIT that mode exits 77, which CTest counts as skipped.
