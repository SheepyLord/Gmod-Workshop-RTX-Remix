# gmod-turbo's engine fixes: what our RTX game could take (bookmarked, 2026-12-16)

The user, 2026-12-14: "check and review https://github.com/Facepunch/garrysmod-requests/issues/3482 and find whether
there is anything to take and adapt to accelerate our game"; on 2026-12-16, after the review: "Bookmark this, we
continue to check this in the future." Nothing is built. This is the review, kept for that later check.

## What the issue and the project are

- **The issue** (opened 2026-12-07, no reply from Facepunch; its comments are about the code being AI-written) lists
  about fifteen native bottlenecks of the x86-64 branch's Garry's Mod with the author's measurements (launch to menu,
  disconnect freeze, join time, DarkRP frame rates) and links an MIT-licensed proof of concept, `slpkbt/gmod-turbo`.
  Every number in it is the author's; none was measured here.
- **The project** (C++20, built with Zig) is a `d3d9.dll` proxy in `bin\win64` with DXVK 3.2 behind it, for the
  x86-64 beta branch only. It patches the engine in memory: byte-pattern scans tied to one build, vtable hooks found
  through RTTI with hard-coded object offsets, and Lua injected through `luaL_loadstring`. A signature that is not
  found is skipped with a log line. Its patches are written while the game runs without suspending threads, and it
  has no per-fix switch beyond its ini. Its vendored LZMA is the decoder we already have in `third_party/lzma`; the
  MIT licence would allow reuse with attribution, but anything we take is better re-implemented in our engine guard's
  framework (per-engine signatures, ADR 0309; signed render recipes, ADR 0311; run checks).
- **Beside our RTX package**: in an RTX start our loader has loaded the Remix runtime, itself a `d3d9.dll`, before the
  engine asks for one, so gmod-turbo's proxy never loads and none of its patches run, silently. Without RTX its DXVK
  and its patches run on top of our modules (file-system hooks twice where the player opted in to the load
  accelerator without RTX). Players on the default and dev branches get none of it: it supports the x86-64 branch only.

## Candidates, in the order to check them

| # | Fix | What to measure first | Where it would go |
|---|---|---|---|
| 1 | **The 10-30 s freeze when leaving a server**: `CLuaInterface::Shutdown` cancels `http.Fetch`/`http.Post` (`CLuaCurlHTTPRequest`) and `sound.PlayURL` (`CPlaySoundThread`) threads with a `Join` that waits forever on the main thread. Our disconnect work (ADRs 0247, 0254, 0261, 0262) fixed crashes there, not this wait. | Reproduce with a hung `http.Fetch` and a stalled radio stream; time `disconnect` 20 times with and without an asynchronous cancel, under RTX with the engine guard loaded. | The engine guard: an RTTI-found hook, its flag offsets from a signature on each engine line. |
| 2 | **"Starting Lua" on servers with many Lua files**: `GModDataPack::FindFile` compares every entry of `client_lua_files` on each `include`/`file.Exists` (O(N) per call), and `CLuaDatapack::SetFileContents` writes each received file to `cache/lua/` on the main thread. | The load overlay's "Starting Lua" time on a join to a server with 1,500+ Lua files (or a listen server with a large Lua set). Drop both if they cost under about a second. | The engine guard: a hash index of the table and the cache writes moved off the main thread, a signature per engine line. |
| 3 | **LuaJIT's machine-code area** (`jit.opt.start('maxmcode=16384', 'maxtrace=8000')`; GMod keeps LuaJIT's 512 KB default). | The lag report and frame-time p99 over five minutes of an add-on-heavy game, A/B in one session. | Companion Lua, client realm (no native code). |
| 4 | **SQLite in WAL mode** for `cl.db`/`mn.db`/`sv.db` (`PRAGMA journal_mode=WAL`), with `synchronous=NORMAL`, never the project's `OFF`, which can corrupt a player's database on a crash. | `sql.Query` hitches with a `sql`-heavy add-on, and a forced crash to show `cl.db` survives. | Companion Lua. WAL is stored in the database file and leaves `-wal`/`-shm` files beside it: a player-visible change to their data, so the user decides. |
| 5 | **Spawn icons over several frames**: `SpawnIcon:SetModel` bursts freeze the game for 1-3 s when a big spawn menu or inventory opens; the project queues them (12 at once, then 16 a frame). | The Q menu's open time with a large spawn list; that add-ons overriding `SpawnIcon.SetModel` keep working. | Companion Lua (ADR 0240 already paces ARC9's icons). |

Also seen, lower value for RTX players: `CTransitionTable::CreateTransitionOps`' O(N²) deduplication in
`shaderapidx9.dll` on map load (still runs under Remix; measure with the load overlay before anything), deduplicated
console floods, the `vstdlib` thread pool clamped to 3-4 workers (the frame is the GPU's under RTX), Lua compression at
LZMA level 0 for a hosted game, `fps_max`'s unarchived default of 150 (above what path tracing reaches).

## Already ours

No texture preload at the end of a map load (`mat_forcemanagedtextureintohardware`, R28, ADR 0142), repeated font
definitions made once (R28), failed file-system lookups and add-on searches answered from memory (the load accelerator,
ADR 0140), a load's reads read ahead (ADR 0242), Windows Error Reporting's snapshots off (ADR 0142), the lag report.

## Not to take

- **Occlusion culling and throttling** of props, particles, bones, interpolation and `ClientThink` for what the player
  cannot see: path tracing needs that geometry for reflections, shadows and indirect light, which is why RTX sessions
  run `r_novis 1` and submit the whole map.
- **The D3D9 state and resource cache**: under RTX the `d3d9.dll` is Remix, which owns that state and records draws.
- The replacement memory allocator on `g_pMemAlloc` (shared with Remix's allocations in one process), the rewrite of
  the Workshop download pipeline, multi-connection FastDL, the `ents.*` caches (they change what Lua sees), CPU
  affinity and MMCSS, `synchronous=OFF`, and any byte patch without a per-engine signature record.

## When it is checked again

Start from the candidates' measurements above, in the PoC under `out\r10\poc.lock` and on the dev branch's copy too
([docs/TESTING.md](../TESTING.md#before-an-upload-or-a-loader-release-the-dev-branch-and-windows-defender-2026-12-14));
look at the project's newer commits first (reviewed at the state of 2026-12-13, v6.1). The review's working copies of
its sources were under `out/tmp/gmod-turbo/`, which is not kept.

## Validated (2026-12-17)

Checked again at the user's request of 2026-12-17 against gmod-turbo v6.3.0 (`22a73fab`), in the copies of the public
and dev builds and in the PoC, under RTX: [gmod-turbo-validation-report.md](gmod-turbo-validation-report.md). The
disconnect freeze (25.6 s with a stalled stream, 3.8 s with three hung downloads, under 1.3 s with the prototype), the
spawn icons and LuaJIT's trace limits are worth building our own way; WAL is the user's call; "Starting Lua",
`CreateTransitionOps`, the LZMA level and the GC drain measured too small or worse. Nothing built until the user
chooses.
