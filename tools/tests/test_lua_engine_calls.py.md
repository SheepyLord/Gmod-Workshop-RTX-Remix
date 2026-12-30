# test_lua_engine_calls.py

No shipped Lua calls a function of the game that is known to do harm however it is used. The functions and the reasons are
the table `AVOID` in the test:

- `file.AsyncRead`: an answer that is still under way when a map ends reaches the next map's Lua, where it gives back the
  reference that now has the number of its callback, somebody else's ([RESEARCH.md](../../docs/RESEARCH.md), 2026-12-24).

```powershell
python -E -s tools/tests/test_lua_engine_calls.py
```

Reads every `.lua` under `packages/`, `companion/` and the add-ons of the glass, fire and smoke, VR and load accelerator parts, without
comments and strings; sources, tests and licences are left out. Writes nothing. Exit codes: unittest's.
