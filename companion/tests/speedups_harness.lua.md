# speedups_harness.lua

Runs one of the companion's three speed-ups of 2026-12-17 against stand-ins for the game, under LuaJIT
([ADR 0403](../../docs/decisions/0403-spawn-icons-over-several-frames.md),
[ADR 0404](../../docs/decisions/0404-luajits-trace-limits-raised.md),
[ADR 0405](../../docs/decisions/0405-gmods-databases-in-wal-mode.md)).

Usage: `luajit speedups_harness.lua <file> <scenario>`; prints `PASS <scenario>` and exits 0, or fails an assertion
(nonzero exit). Changes no files.

| Scenario | File | Checks |
|---|---|---|
| `icons` | `client/nativeloader_spawnicons.lua` | 40 icons in a frame: every icon's model name, skin and tooltip at once, the first 12 images at once, 16 the next frame, the rest the frame after, skin and body groups reach the image, no instance method left; a second `SetModel` before the drain wins; a rebuild applies the waiting image first; a removed image is skipped; installed once |
| `icons_off` | the same | `nativeloader_spawnicon_pacing 0`: every image at once |
| `icons_error` | the same | the icon's own `SetModel` fails after its image call: the error reaches the caller, no instance method left, the image call applied at the next frame |
| `jit`, `jit_server` | `client/` and `server/nativeloader_luajit.lua` | the two limits raised at load, no flush; the setting at 0 puts LuaJIT's limits back with a flush; at 1 raises them again; one flush per map, at the first `Think` after `InitPostEntity`, not earlier and not again ([ADR 0521](../../docs/decisions/0521-code-compiled-while-loading-is-thrown-away-once.md)) |
| `jit_missing` | `client/nativeloader_luajit.lua` | no `jit`: nothing done, no error |
| `sql`, `sql_already`, `sql_server` | `client/` and `server/nativeloader_sqlite.lua` | WAL and `synchronous=NORMAL` at load (WAL not asked again when it is already); the setting at 0 puts the journal back, at 1 WAL again |
| `rtx_off` | each file | a start without RTX: the file returns before touching anything |

Run by [`test_speedups.py`](test_speedups.py.md).
