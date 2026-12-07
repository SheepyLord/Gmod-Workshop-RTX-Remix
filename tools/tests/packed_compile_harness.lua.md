# packed_compile_harness.lua

LuaJIT harness for [`loader/client/packed_compile.lua`](../../loader/client/packed_compile.lua.md), the compiler
bridge an exact reviewed packed-Lua transport captures ([ADR 0358](../../docs/decisions/0358-reviewed-packed-lua-startup.md),
[ADR 0363](../../docs/decisions/0363-the-server-view-stands-aside-instead-of-disconnecting.md)). It stands in for
GMod's `CompileString` (`loadstring`, with `handleError` false returning the error text) and for the module's three
`__NATIVELOADER_PACKED_*` functions, loads the bridge and runs one scenario.

```powershell
luajit tools\tests\packed_compile_harness.lua loader\client\packed_compile.lua <scenario>
```

| Scenario | Checks |
|---|---|
| `stock` | pinned stock bytes compile in the real realm and no failure is reported |
| `view` | a server chunk is compiled into the view's environment |
| `no_view` | before the view exists a server chunk still compiles, in the real realm, and the module is told once (it was dropped as a no-op before ADR 0363) |
| `syntax_error` | a syntax error comes back as text when `handleError` is false |
| `odd_arguments` | a call that is not the transport's shape gets `CompileString`'s own answer, its error included |

**Output:** `PASS <scenario>` on stdout and exit 0; `FAIL <scenario>: <why>` on stderr and exit 1.
**Side effects:** none. Run by [`test_packed_compile.py`](test_packed_compile.py.md).
