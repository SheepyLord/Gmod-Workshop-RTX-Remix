# gmod-turbo's optimizations: what is safe for our RTX game, and what it gains (2026-12-17)

Claude, 2026-12-17. The user: "In a nested session, please continue the gmod-turbo validation, catch up with main.
https://github.com/slpkbt/gmod-turbo Decide whether their optimizations could be implemented into ours safely and
measure the improvements." Branch `claude/gmod-turbo-validation-4adea4` from `main` `914e4de0`. This continues the
bookmarked [review](gmod-turbo-review.md) of 2026-12-16. Nothing is shipped: prototypes ran only in test copies, and
the user chooses what to build (the [question at the end](#what-the-user-decides)).

**Measured** means read in a game session or from the game's own binaries. **Inferred** means worked out from measured
numbers and the code, and not shown by an A/B.

## Verdicts

| # | gmod-turbo's fix | Reaches our players | Verdict | Measured gain (RTX starts) | Where |
|---|---|---|---|---|---|
| 1 | `ILuaThreadedCall::Cancel` without the main thread's wait (the freeze when leaving a game) | every branch; the code is the same on all five builds read | **Take, our design** | stalled `sound.PlayURL`: `disconnect` 25.6-25.8 s → 0.84-0.87 s; three hung `http.Fetch`: 3.71-3.81 s → 1.04-1.25 s | engine guard |
| 2a | `GModDataPack::FindFile` hash index | x86-64 branch only: the default and dev builds already look the name up by index | Not take | about 20-60 µs a Lua lookup on x86-64, about 60 ms over 1,500 includes (inferred) | — |
| 2b | `cache/lua` writes off the main thread | every branch, first join to a server only | Not take | at most 0.12-0.17 s for 1,500 files | — |
| 3 | LuaJIT `maxtrace`/`maxmcode` raised | every branch | **Take, only the two limits** | none in our package's own sessions (not readable); 1,500 distinct hot functions a frame: p99 25.0-27.8 ms → 8.5-8.6 ms | companion Lua |
| 4 | SQLite in WAL mode | every branch | **The user decides** (it changes their database files) | an unbatched write 0.31-0.38 ms → 0.009 ms | companion Lua |
| 5 | `SpawnIcon:SetModel` paced over frames | every branch | **Take, our design** | a 500-icon list: worst frame 152-178 ms → 48-64 ms | companion Lua |
| — | `CreateTransitionOps` dedup removed (byte patch) | every branch | Not take | 37-48 ms a reload, 84 ms a first load | — |
| — | LZMA level 0 for the Lua the game compresses | every branch | Not take | none: single-player loads compressed nothing | — |
| — | per-frame LuaJIT GC "drain" (v6.1) | every branch | Not take | mixed: p99 worse under allocation load | — |
| — | network channel tuning (v6.2) | servers only | Not take | not measured: `rate` is a value servers see | — |
| — | server browser rework (v6.2, v6.3) | main menu | Not take | not measured: menu feature, not our game's speed | — |

## What changed in gmod-turbo since the review

The review read the state of 2026-12-13 (v6.1.0, commit `63cb2e85`). Since then:

- **v6.2.0** (`916a5136`, 2026-12-13): a multi-threaded server browser (UDP A2S queries on 8-16 threads, every
  category, a JavaScript batcher in the menu) and "stall-free CNetChan Lua download tuning": the console variables
  `rate`, `net_maxfragments`, `net_splitpacket_maxrate`, `net_splitrate`, `net_maxroutable`,
  `net_queued_packet_thread`, `net_compresspackets` set by the proxy.
- **v6.3.0** (`22a73fab`, 2026-12-16): signatures for the **public build 27128702** next to the x86-64 beta (the
  build the user's field game runs), the server browser's VPN and version fixes. gmod-turbo now reaches players of
  the default branch too, outside RTX starts. In an RTX start our loader has loaded the Remix runtime, a
  `d3d9.dll`, before the engine asks for one, so its proxy never loads (the review's reading, inferred, not tested:
  gmod-turbo's binaries were never run). Its own note confirms one of our findings: "On public win64,
  GModDataPack::FindFile already queries INetworkStringTable::FindStringIndex directly".

Read from a clone of the repository at `22a73fab` (MIT, "Copyright (c) 2026 Anton (slpkbt)"); none of its binaries,
build scripts or installers were run. Nothing of it is copied here: the prototypes below are our own code.

## How it was measured

- **Copies**: the copy of the public build 27128702 (the field game's build, from Steam's manifest), the dev
  branch's copy (build 27072695, [ADR 0399](../decisions/0399-releases-checked-on-the-dev-branch-and-scanned-whole.md))
  and the PoC (x86-64, engine of 2026-11-12). Each with the published RTX package of `55a2e1ba`
  (`0.0.0-dev.20261217040340+6828d275`, the `.gma` checked by its SHA-256 against `published.json`) and the loader
  of `main`, under RTX, gm_flatgrass at 1920x1080 on the hidden desktop, the shared lock held. Never the field game.
- **Four launches** of 3-6 minutes each (about 17 minutes in all), every comparison inside one launch (stock and changed
  alternate, most pairs twice). Other sessions' tests ran meanwhile (processor 22-34 % busy before each launch):
  absolute timings between launches are not compared.
- **A driver** (scratch, kept in the session notes, not in the repository) wrote each map's scenario, waited for a
  probe add-on's line, sent `disconnect` through the console and timed the game window's silence from outside
  (`SendMessageTimeout` every 20 ms); a test module timed each `Cancel` in the game; a sampler suspended the main
  thread 1,000 times a second during map loads and counted the samples whose instruction or live stack lay in
  chosen engine functions (their bounds from each DLL's `.pdata`).
- A local server answered the probe's requests: one that sends audio headers and then nothing (held 30 s). GMod
  refuses `http.Fetch` to local addresses ("Requests to local resources are not allowed"), so the hung requests
  went to `203.0.113.1`, a documentation address (RFC 5737) no router delivers: a dead server, with no data sent.

## 1. Leaving a game with a download or stream pending (take, our design)

**The mechanism (measured, in the binaries).** `CLuaInterface::Shutdown` (lua_shared, `CLuaInterface` vtable slot 56)
calls slot 3 of every pending `ILuaThreadedCall` (the sub-object at +0x20) and then closes the Lua state. Slot 3 of
`CLuaCurlHTTPRequest` (`http.Fetch`, `HTTP`) sets the request's cancel flag, joins its worker thread and deletes the
request; the worker checks the flag between `select` calls of at most 1 s, so each pending request costs the main
thread up to 1 s, one after another. Slot 3 of `CPlaySoundThread` (`sound.PlayURL`) joins a worker that waits in
`BASS_StreamCreateURL`, which has no cancel: GMod's `gmod_audio.dll` sets BASS's `NET_PREBUF_WAIT`, and BASS has no
read timeout by default, so a stream that answers and then sends nothing holds the join until the server closes.
`http.Fetch`'s own timeout is 60 s (`GetInt("timeout", 60)` clamped to 1-3600, `CURLOPT_TIMEOUT`); a stream server that
never answers fails by itself after 5 s (`BASS_ERROR_TIMEOUT`, measured).

**The same code on every build.** Both slot-3 functions, byte for byte except their call offsets, in the public
builds 27128702 and 25375506, the dev build 27072695 and the x86-64 builds of 2026-11-12 and 2026-12-02 (`client.dll`;
`server.dll` has the HTTP class too). Found by RTTI (`.?AVCLuaCurlHTTPRequest@@`, `.?AVCPlaySoundThread@@`, the
complete object locator at offset 0x20), no per-engine record needed.

**Measured** (main thread in `Cancel` from the test module; `disconnect` = the window silent from the command to the
menu):

| Copy (launch) | Pending at `disconnect` | Stock: in `Cancel` | Stock: `disconnect` | Prototype: in `Cancel` | Prototype: `disconnect` |
|---|---|---|---|---|---|
| public | nothing | — | 0.83-1.06 s (4 times) | — | 0.84-0.87 s (2) |
| public (run 2) | 3 hung `http.Fetch` | 2.95 s, 3.09 s (each ≤ 1.006 s) | 3.76 s, 3.81 s | 3 × 50 ms | 1.25 s, 1.04 s |
| dev | 3 hung `http.Fetch` | 2.86 s | 3.71 s | 3 × 50 ms | 1.20 s |
| public (runs 1, 2) | a stalled `sound.PlayURL` | 24.78 s, 24.76 s | 25.63 s, 25.62 s | 50 ms | 0.85 s, 0.84 s |
| dev | a stalled `sound.PlayURL` | 24.80 s | 25.66 s | 50 ms | 0.85 s |
| PoC (x86-64) | a stalled `sound.PlayURL` | (not logged) | 25.83 s | 50 ms | 0.87 s |

The background thread finished the engine's own `Cancel` 0.8-0.9 s (HTTP) and 24.8 s (stream) later, while the next
map loaded, without a fault in the 11 map changes after a hand-over. **A quit with a stream pending**, handed over, four times (public twice,
dev, PoC): exit code 0, the harness's normal quit, no crash report.

**Safety.** gmod-turbo's comment that the two destructors are "pure C++/libcurl/BASS cleanup with ZERO touches to
lua_State/CLuaInterface" is wrong: both free a Lua reference (`ReferenceFree`, slot 36 of the client's
`ILuaInterface`) when the reference's recorded state id equals the realm's current one. It is safe only because the
engine increments that id **before** `CloseLuaInterface` in both shutdown functions of `client.dll` and `server.dll`
(measured in the public, dev and x86-64 builds, both DLLs: `inc dword ptr [id]`, then the close, then the interface
pointer cleared): a deferred destructor sees a stale id and leaves Lua alone, in the closed state and in the next one. Beyond
that the worker and the deleting thread touch only the request object, curl and BASS (`gmod_audio`'s channel `Stop`
and `Destroy` are `BASS_ChannelStop`, `BASS_StreamFree` and friends, which BASS allows from any thread). gmod-turbo also
starts a thread for every call and never waits; the prototype waits up to 50 ms, so a request that ends quickly is
cancelled exactly as before, and pins the DLL whose code its thread runs (`client.dll` or `server.dll`, which the
engine unloads only at quit). Nothing changes on the network or in what a server's Lua sees; no Lua function is
replaced. The change is one vtable slot each in `client.dll` and `server.dll`, swapped with one aligned store, as the
engine guard already does for the colour cap, the queue check and the matrix guard.

**Cost and risk.** A stalled stream keeps one thread and one socket until the remote server closes it or the game
ends. A future build whose `Cancel` differs is left alone (exact code check). Not tested on a server the player joins
(the shutdown path is the same) or with gmod-turbo itself installed.

**Where.** A new part of the engine guard, every realm's load, once per process, Remix starts only, the second copy
reading the first's state as the other parts do; a status field and a count in `nlengineguard`, tests on the installed
games' DLLs and on stand-ins, an ADR.

## 2. "Starting Lua" with many Lua files (not take)

- **`FindFile`'s linear scan is x86-64 only (measured).** gmod-turbo's 35-byte loop pattern occurs once in the x86-64
  builds' `client.dll` (rva `0x83712` in the PoC's, `0x7da42` in the build of 2026-12-02) and not at all in the public
  and dev builds, which v6.3's own note explains. Timed in the game (3,000 calls of `file.Exists`, dev against the
  PoC): 80 → 102 µs for a file that exists, 149 → 209 µs for one that does not: about 20-60 µs a lookup more on
  x86-64, which with the other differences of the two installs bounds the scan's cost, about 60 ms over 1,500
  includes (inferred). And the x86-64 branch has begun to say it will be removed.
- **`cache/lua` writes (measured).** 1,500 files of 4 KiB and of 16 KiB, created, written and closed as
  `CLuaDatapack::SetFileContents` does, Windows Defender's real-time scan on: 122-167 ms in all, 0.08-0.11 ms each,
  the slowest single one 2-10 ms, on both the copies' drive and the field game's. A first join to a server with 1,500
  Lua files could save at most that; later joins read the cache. Below the review's threshold of about a second.

## 3. LuaJIT's trace limits (take, only the two limits)

**Measured.** LuaJIT 2.1.0-beta3 compiles in both the client and the server realm (a 6-million-iteration loop in
7.8-15 ms, about 1-2.5 ns an iteration: compiled code), with its default limits. GMod blocks `jit.attach` and
`jit.util.traceinfo` answers nothing, so how many traces a real game holds cannot be read from Lua.

When a game's hot Lua needs more than 1,000 traces (`maxtrace`) or 512 KiB of machine code (`maxmcode`), LuaJIT
flushes every trace and starts again. A capacity test (N distinct hot functions, a flush before each configuration,
dev copy): 400 functions, no difference (1.04-1.19 µs a call); 4,000 functions, 5.85-5.98 µs a call with the defaults
against 1.87-1.89 µs with `maxtrace=8000`, `maxmcode=16384` (two pairs); 1,500 functions, 5.75 against 1.17 µs in the
first pair, equal in the second. A frame A/B in the PoC, 1,500 distinct hot functions called once a frame (a stand-in
for many add-ons' hooks), 12 s windows:

| Limits | Frames | Mean | p50 | p99 | Frames over 3x p50 |
|---|---:|---:|---:|---:|---:|
| default | 699 | 17.2 ms | 16.2 ms | 27.8 ms | 0 |
| raised | 2,325 | 5.16 ms | 5.01 ms | 8.54 ms | 0 |
| default (2) | 1,572 | 7.64 ms | 5.19 ms | 25.0 ms | 202 |
| raised (2) | 2,345 | 5.12 ms | 4.92 ms | 8.58 ms | 0 |

**Safety.** Two numbers per Lua state, no change to what runs or how: up to 16 MiB of machine code where LuaJIT allows
512 KiB, placed near its VM as now; when no area can be placed LuaJIT flushes, as it does today. Code that compiles
now compiles then; only the flush cycle goes. Not gmod-turbo's whole set: `jit.on()` is not needed (the compiler is
on), and its `hotloop`, `hotexit` and unrolling changes alter what gets compiled. Nothing a server sees.

**Gain.** None measurable with our package alone; a game whose add-ons hold more than 1,000 hot traces would lose its
flush cycles (the synthetic case above: 2-3 times the frame rate). Not measured with the user's Workshop set.

**Where.** The companion's Lua: `jit.opt.start("maxtrace=8000", "maxmcode=16384")` in the client and server realms at
start (and the menu's); switchable for a comparison.

## 4. SQLite in WAL mode (the user decides)

**Measured** (client realm, `cl.db`, 150 statements each, alternating twice in one launch). GMod opens its databases
with `journal_mode=delete` and `synchronous=0` (OFF) already, so gmod-turbo's `synchronous=OFF` is GMod's own setting:

| | Stock: insert | Stock: update | WAL + `synchronous=NORMAL`: insert | WAL: update | select, stock → WAL |
|---|---|---|---|---|---|
| public | 0.31-0.33 ms (p99 0.42-0.62) | 0.31 ms | 0.009 ms (p99 0.03) | 0.009 ms | 0.012 → 0.003 ms |
| dev | 0.38 ms (p99 0.52-0.58) | 0.35-0.37 ms | 0.009 ms (p99 0.03) | 0.009 ms | 0.011-0.013 → 0.003 ms |

The cost is the journal file each unbatched write creates and deletes. An add-on writing 100 rows one by one in a
frame costs 31-38 ms there today and under 1 ms in WAL.

**Safety and what changes for the player.** WAL is stored in the database file and adds `cl.db-wal` and `cl.db-shm`
(and the same for `sv.db`, `mn.db`) beside it. With `synchronous=NORMAL` a crash of the game loses nothing committed;
a power cut can lose the last commits, as GMod's OFF already can today. A tool that copies only `cl.db` while the game
runs misses rows not yet checkpointed. Going back is `PRAGMA journal_mode=DELETE` when no other game has the file
open. The probe restored the copies' journals.

**Where.** The companion's Lua, each realm at start, idempotent. Not built: the user decides.

## 5. Spawn icons over several frames (take, our design)

**Measured** (a frame with 500 `SpawnIcon`s of HL2 props, alternating stock and paced, 4 s of frames each):

| Copy | Stock: worst frame | Stock: frames over 50 ms | Paced: worst frame | Paced: frames over 50 ms | p99, stock → paced |
|---|---|---|---|---|---|
| public | 162.8 ms, 152.4 ms | 3, 2 | 49.4 ms, 47.6 ms | 0, 0 | 14.7-21.1 → 19.4-19.6 ms |
| dev | 177.5 ms, 164.4 ms | 2, 2 | 63.6 ms, 51.5 ms | 2, 1 | 18.1-25.7 → 21.6-22.3 ms |

Mean frame time unchanged (4.5-5.1 ms); the icons appear over about 30 frames.

**Our design, not gmod-turbo's.** gmod-turbo replaces `SpawnIcon.SetModel` with its own copy of GMod's body and also
throttles every hidden `DHTML` panel's `Think`. Ours keeps GMod's `SetModel` (and any add-on's wrapper of it) and
defers only its one costly call, `self.Icon:SetModel(...)` (the C++ model image), past the first 12 in a frame, 16 a
frame after; the model name, skin, body groups and tooltip are set at once as now; a pending image is applied first
when the icon is rebuilt (`RebuildSpawnIcon`). No `DHTML` throttle.

**Where.** The companion's Lua, client realm.

## Lower-value items, measured or read

- **`CTransitionTable::CreateTransitionOps`'s deduplication** (gmod-turbo patches its `jle` into a `jmp`, claiming
  1.6-2.5 s on DarkRP maps): measured under RTX at 37-48 ms of a gm_flatgrass reload (public, PoC) and 84 ms of a
  first load (PoC), inclusive. A byte patch whose effect is a larger transition table; not worth it.
- **LZMA level 0 for the Lua the game compresses** (a byte patch of the immediates in `GModDataPack::AddOrUpdateFile`
  and its client counterpart): the compressors' code was on the main thread's stack in no sample of any load,
  first or later, on the public, dev and x86-64 builds; `AddOrUpdateFile` itself took 97-288 ms a load. Nothing to
  gain in single-player.
- **The per-frame GC "drain" of v6.1** (pause 165, stepmul 220, up to 16 steps of 16 KiB in 0.45 ms a frame): with our
  package alone the longest frame fell from 21.5 to 10.4 ms at the same p99 (8.2 against 8.1 ms, one window each);
  with an allocation load added (a 110-130 MiB heap, about 60 KiB of garbage a frame), the longest frame fell from
  18.6-19.3 to 15.5-16.8 ms but p99 rose from 9.3-9.6 to 13.1-13.3 ms and frames over three times the median from 15-17
  to 32-35. Not a win.
- **The network channel tuning of v6.2** changes how the client paces packets and its `rate`, a value every server
  sees; no gain for path tracing. **The server browser rework** changes the menu's queries and page. Neither taken.
- Unchanged from the review: no occlusion culling, throttles or D3D9 cache (path tracing needs the whole scene), no
  allocator replacement, no CPU affinity, no byte patch without a per-engine record.

## What was not tested

The user's field game and its Workshop set; a server the player joins; gmod-turbo itself beside our package; frame
times at 4K; the GC drain and the trace limits with real add-ons instead of synthetic load.

## What the user decides

Which to build: the disconnect fix (engine guard), the spawn icon pacing and the trace limits (companion Lua), and
whether WAL may change the players' databases. Each would get its tests, an ADR and a changelog line, on a branch,
merged only on the user's word.

## Built (2026-12-17)

The user chose all four ("Disconnect fix", "Spawn icon pacing", "LuaJIT trace limits", "SQLite WAL"). Built on this
branch, commit `77521be7`, and merged into `main` on 2026-12-17 at the user's word ([the merge](#merged-2026-12-17)):

- **The engine guard** ([ADR 0406](../decisions/0406-pending-web-requests-and-streams-no-longer-hold-the-main-thread.md)):
  `engine_guard/threaded_cancel.{h,cpp}`, every realm's load, the three slots found by RTTI and their exact code, the
  engine's `Cancel` on a thread of its own after at most 50 ms, the owning DLL pinned at the first hand-over, a console
  line once; `nlengineguard.threaded_cancel`, `nlengineguard.ThreadedCancel()`, `-nl_threaded_cancel_off`. Seven new
  test cases (the finder passed on the public, dev and x86-64 DLLs; all 110 of the guard's cases pass). The fixes
  part's two engine guard modules rebuilt and imported (`repo_builds.py refresh`).
- **The companion** ([ADR 0403](../decisions/0403-spawn-icons-over-several-frames.md),
  [ADR 0404](../decisions/0404-luajits-trace-limits-raised.md), [ADR 0405](../decisions/0405-gmods-databases-in-wal-mode.md)):
  `nativeloader_spawnicons.lua` (client), `nativeloader_luajit.lua` (client and server), `nativeloader_sqlite.lua`
  (client and server), each in RTX starts only, each with its setting; 14 scenarios under LuaJIT
  (`companion/tests/test_speedups.py`), the render guard's list of bundled paths. `mn.db` is left as it is (the menu
  writes rarely and the player's setting is not known at menu start), which narrows what the question described.

**Checked in a game.** The gate passed (`tools\test.ps1 -Config Release` in a short worktree: conventions, 64 CTest
tests, 2,926 Python tests). A package built from `77521be7` (`0.0.0-dev.20261217191121+555f6e39`, checked by `nlctl`),
one launch on the copy of the public build under RTX (gm_flatgrass, 1920x1080), every switch flipped inside it:

| What | Measured |
|---|---|
| The engine guard's part | `nlengineguard.threaded_cancel`: "installed by the other copy of this module" (the menu realm's copy), 3 slots |
| `disconnect`, stalled `sound.PlayURL` | 0.90 s (stock: 25.6 s in the launches above); the console line once |
| `disconnect`, three hung `http.Fetch` | 0.97 s (stock: 3.76-3.81 s) |
| Quit with a stream pending | exit 0, the harness's normal quit, no crash report |
| `cl.db` | `journal_mode=wal`, `synchronous=1`; an insert 0.010 ms (mean, 150) |
| LuaJIT, 4,000 distinct hot functions | 1.74 µs a call as shipped, 5.85 µs with `nativeloader_luajit_limits 0`, 1.70 µs back at 1 |
| 500 spawn icons, worst frame | 26.2 and 22.1 ms paced, 104.4 and 106.1 ms with `nativeloader_spawnicon_pacing 0` |

The same launch on the dev branch's copy (ADR 0399): the part installed (3 slots); `disconnect` 0.87 s with a stalled
stream and 1.06 s with three hung downloads; quit with a stream pending clean; `cl.db` in WAL, an insert 0.010 ms;
4,000 hot functions 1.59 µs a call as shipped, 5.40 µs with the limits back; 500 icons, worst frame 27.1 and 21.9 ms
paced, 104.4 and 102.2 ms without. Windows Defender (`tools/av_check.py`) found the package and its 2,426 unpacked files
clean. Both copies were put back afterwards (the deployment rolled back, the loader uninstalled, their 2,901 and 2,870
Steam files verified). The test package is kept outside the repository for a later try; the merge's own build is what
the Workshop item would get.

## Merged (2026-12-17)

The user approved the merge on 2026-12-17 ("Validate and Merge the passed branches to main", then all four in the
list), with three other branches: the stacked ragdolls (ADR 0416), a player without RTX joining without an error notice,
and the physical fingers plan. They were combined on `integrate-2026-12-17` from `main` at `4f261975`. The disconnect
decision was numbered 0402 on this branch; the GMod MCP server took 0402 on `main` first, so it is ADR 0406, renumbered
only in the lines this branch added, and the engine guard's two modules were rebuilt for its console line
(`tools/ci/repo_builds.py refresh`).

The combined branch's checks before the push:

- **The Release gate** (`tools\test.ps1 -Config Release`): conventions, 64 CTest tests, 2,928 Python tests.
- **The package** built from it (`tools\build_package.py --require-nlctl`): `0.0.0-dev.20261217200747+1869e217`,
  2,424 files, 3,509,495,190 bytes, checked by `nlctl`.
- **Windows Defender** (`tools/av_check.py --copy --wait 300`): the `.gma` and its 2,426 unpacked files clean.
- **One RTX start each** with the released loader 1.1.0 to gm_construct with the add-ons, on the copies of the public
  build 27128702 and the dev build 27072695 and on the PoC (x86-64): the map loaded, RTX active, a normal quit; the
  engine guard's threaded cancel installed (`installed` in the server realm, `installed by the other copy of this
  module` in the client's), `cl.db` and `sv.db` in WAL with `synchronous` 1, the spawn icon pacing on; every copy put
  back clean, its `user.conf` files unchanged.
- **The dev copy** also printed a Lua error from the RTX fixes' map lights at map start
  (`cl_remix_api_map_lights.lua:846`: the client's `util.TraceHull` returned nil). The published package of `55a2e1ba`
  printed the same in the same copy, and the copies of the public build and the PoC printed nothing, so it is not this
  merge's; reported to the user (ADR 0399). The dev copy's build is from 2026-12-02; the dev branch's current one was
  not compared (steamcmd downloads its update, and only a Steam install switched to dev can refresh the copy).
