# test_leftovers_lua.py

Tests for [ADR 0206](../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md): the companion's clean-up
of RTX a removed loader left, and the gates that keep the package's Lua out of starts without RTX.

```powershell
python -I tools\tests\test_leftovers_lua.py
```

- **Sources:** every companion autorun but the five that decide for themselves (`!!!!nativeloader_engine_guard.lua`,
  `_nativeloader_guard.lua`, `_nativeloader_effect_categories.lua`, `server/nativeloader_leftovers.lua` and, since
  ADR 0235, `client/nativeloader_leftovers_popup.lua`, which [`test_leftovers_popup.py`](test_leftovers_popup.py.md)
  checks) starts with
  `if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end`; every autorun of the RTX fixes'
  `remixbinary` add-on with the strict form that also accepts the verified multiplayer initializer. So does the fixes' debug add-on (`source/debug/addon/.../rtx_debug.lua`). The load accelerator, which sorts first,
  carries the same decision before its convars and its module: its first top-level `do ... end` block holds the RTX
  decision and, after it, the one other way in (ADR 0318: the capability, the inactive outcome and the process-local
  grant marker), each of whose checks returns when it fails; no `CreateConVar(` or `require` of the module comes before
  the block ends. The engine guard
  publishes the answer before it stops, and sorts first. The clean-up is never sent to clients. Before the module
  load the source must check the RTX start and both `bin/win64/winmm.dll` and `bin/win64/wsock32.dll` through
  `pcall(file.Exists, name, "BASE_PATH")`.
- **Runs** (LuaJIT, [`leftovers_harness.lua`](leftovers_harness.lua.md); skipped without LuaJIT): each gated file
  with and without RTX, and the clean-up's eleven scenarios. Each DLL present on its own keeps the clean-up from
  installing its hook, loading a module or writing state (ADR 0459). The cases check the state for the client's window
  (ADR 0235) and, after a removal, the short window sent as Lua in lines of at most 254 bytes and shown on the client.

Reads only. Exit: unittest's.
