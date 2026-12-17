# mcp_modules.py

Binary modules built and loaded while the game runs, for the GMod MCP server's `gmod_module` tool.

- `compile_module(folder, name, number, realm, source)`: writes `module.cpp` (the agent's source, or
  [`module_template.cpp`](module_template.cpp): `<name>.Build()`, `Hello(who)`, `Sum(...)`) and a forced header
  `gmod_mcp_build.h` defining `GMOD_MCP_MODULE_NAME` and `GMOD_MCP_BUILD`, and compiles
  `gmcl_`/`gmsv_<name>_b<number>_win64.dll` with `cl /std:c++17 /O2 /EHsc /MT /LD` against the Lua interface headers
  vendored in [`third_party/gmod/include`](../../third_party/gmod/README.md) (garrysmod_common a854f237, the commit
  the package's own modules use). `/MT` links the C runtime in, so the DLL needs no runtime the game may lack.
- `build(session, name, realm, source)`: in a game this copy hosts, either realm; on another server a client module
  only (its server realm is the operator's, and loading needs that server's `sv_allowcslua 1`); not before a map.
  Compiles into `<evidence>\modules\<name>\b<n>\` (`build.log`
  beside), lists the copy's `garrysmod/lua/bin/<dll>` in the ledger and copies it there. Each build has a new number:
  a loaded module stays loaded until its Lua state closes, so a new build cannot replace an old file.
- `load(session, name, build)`: `require("<name>_b<n>")` in the build's realm through the session's Lua route; answers
  the keys of the global table `<name>` the module filled and its `Build()`.
- `compiler_environment()`: the x64 MSVC environment from [`tools/lib/VsDevEnv.psm1`](../lib/VsDevEnv.psm1.md)'s
  `Enter-VsDevEnv`, read once per server through Windows PowerShell (without `PSModulePath`, as poc_session does).

Side effects: files under the session's evidence folder; the DLL in the copy's `lua/bin`, removed by the ledger once
the game has exited. Usage: imported only. Tests: [`tests/test_mcp_modules.py`](tests/test_mcp_modules.py.md).
