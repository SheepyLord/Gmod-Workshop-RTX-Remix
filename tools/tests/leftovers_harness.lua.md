# leftovers_harness.lua

LuaJIT harness for [ADR 0206](../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md), run by
[`test_leftovers_lua.py`](test_leftovers_lua.py.md). Two modes:

```
luajit leftovers_harness.lua <repo> trigger <scenario>
luajit leftovers_harness.lua <repo> gate <file> yes|no
```

- **trigger**: runs the companion's real `autorun/server/nativeloader_leftovers.lua` in a mocked server realm (hooks,
  `file.Exists`, `include` of the translations, convars, `require`, `RunConsoleCommand`, `MsgN`).
  In `rtx-start`, `dedicated`, `loader-installed` (only `bin/win64/winmm.dll`) and
  `loader-installed-wsock32` (only `bin/win64/wsock32.dll`), the harness checks that no hook, module load
  or state write occurs. The other cases mock the module load or its `NativeLoaderLeftovers.Remove()` result.
  They cover `no-module`, `not-needed`, `module-error` (nothing visible), `refused`
  (a console line only), `removed` and `french` (the settings set back, console lines, the chat notice after the
  player's first own move, in French), `partly` (what stayed listed). Since ADR 0235 each also checks the state the
  server writes for the client's window (`data/nativeloader_companion/leftovers_state.json`: the outcome, the reason,
  the time), and after a removal the short window it sends: every `SendLua` line is at
  most 254 bytes, they run in a mocked client realm (JSON and a VGUI stand-in from
  [`leftovers_test_lib.lua`](leftovers_test_lib.lua.md)), the source the client compiles is the window file exactly,
  and the window shows the title (French in `french`), the text for a full or partial removal, the way back and OK.
- **gate**: loads an autorun file in an environment that fails on any global other than `NativeLoaderRTXStart` and
  `NATIVELOADER_VERIFIED_MULTIPLAYER`. With `no` (a start without RTX) the file must return without touching
  anything; with `yes` it must go on past its gate (and then fail on the empty environment).

Prints `PASS ...` and exits 0, or fails with the reason. Reads only (the window file among them); writes nothing.
