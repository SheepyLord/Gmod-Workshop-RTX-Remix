# debug_commands_harness.lua

LuaJIT harness for the companion's debug commands,
[`nativeloader_debug.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_debug.lua.md) (ADR 0336,
ADR 0341, ADR 0343). It loads the script with stand-ins for the GMod functions it uses (an in-memory `DATA` folder
with file times, console commands, `CompileString`, convars, players with names, the verified payload's record, the
sky's status) and runs one scenario. A scenario is one of three realms: another player's server (`remote`,
`multiplayer`), single-player (`single`) or a listen host (every other scenario). The stand-in for
`LocalPlayer():IsListenServerHost()` and `game.SinglePlayer()` follows it.

Usage: `luajit tools/tests/debug_commands_harness.lua <path to nativeloader_debug.lua> <scenario>`; prints
`PASS <scenario>` and exits 0, or raises with what failed.

| Scenario | Checks |
|---|---|
| `probe` | a probe written now runs once; `print`, `MsgN` and `debugout` reach its output, the run time ends it, the console line says it ran, the console functions are the originals again, `debugout` keeps appending after the run, its globals reach `_G` |
| `stale` | a probe written before this game started is refused and has no output; one within the 5 s slack runs |
| `names` | names with `/`, `.`, spaces, more than 48 characters or none are refused before any read; a missing probe is named; names are lower case; every read is in `nativeloader_debug/probes/` |
| `errors` | a run error and its traceback reach the output and the console functions come back; a compile error, a probe over 1 MiB and one with a NUL byte are refused; no probe starts inside another |
| `remote`, `multiplayer` | another player's server: neither command is registered and no file is written (ADR 0343) |
| `single` | single-player: both commands exist and a probe runs |
| `left_host` | the realm outlived its host state: the probe refuses before any read and the report refuses before writing |
| `reports` | `all` writes the four reports; the session report counts players without naming them, names the other RTX packages, the convars and the missing channels; the sky report lists the options the sky sent; an unknown report writes nothing; one report by name, in any case |
| `no_rtx` | nothing is registered in a start without RTX |

Run by [`test_debug_commands.py`](test_debug_commands.py.md).
