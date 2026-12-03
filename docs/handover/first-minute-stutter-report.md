# A map's first minute: freezes every 3 s, and the load accelerator after a menu quit (2026-12-03)

The user's report of 2026-12-03: "When user load into a map, as tested in field game like csgo office, the game has a
lot of severe stuttering in the first minute and especially when walking around. You can test this in field game to
find out the cause and implement fix. You can end field game when finished."

The map was gm_csgoagency (CS:GO's Agency, an office building), the user's last loads in the load overlay's history.
Three causes were found and fixed in the package; a decision on the first was the user's ("When first used").

| | Before | After |
|---|---|---|
| A game a player hosts, a map's first half-minute | the Model Hotloader made its ten kept characters ready one every 3 s, each a freeze of 0.15-0.8 s | no character made ready ahead; each loads at its first use ([ADR 0326](../decisions/0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md)) |
| The start after a quit from the main menu | the load accelerator's hooks left out once: that start's first map load twice as long, its first minute's freezes longer | the hooks kept; only a crash or a forced end leaves them out once ([ADR 0327](../decisions/0327-a-clean-quit-before-a-map-keeps-the-load-accelerators-hooks.md)) |
| A second after the map's start, and 30 s in | the Hotloader's Workshop scan and the Character Motion Importer's index prune looked at every file in one frame: 0.24-10.7 s and 1.3 s | the scan takes 4 ms of a frame until it is done; the prune lists its folders once instead of looking for each file ([ADR 0328](../decisions/0328-scans-after-a-maps-start-take-a-share-of-each-frame.md)) |

## How it was measured

All runs in the user's field game (the default branch's 64-bit build, loader 1.0.4, 821 Workshop add-ons, the
memory profile high, 3840x2160), started on a hidden desktop by a scratch driver in the worktree's
`out/stutter/tools` (not tracked): `stut_run.py` (the field run of load-speedup round 2's `field_run.py`, adapted to
`gmod_win64.exe`: the shared PoC lock, the user's launch options, the console log read from its size before the
launch, the field's own settings put back before the quit, the load overlay's history and the lag reports put back),
`stut_probe.lua` (a probe in both realms, sent at "Clientside Lua startup!" through a `data/` file and one
`lua_run_cl`/`lua_run` line each: every frame timed in `PreRender`, a line a second and one per frame of 40 ms or more;
the player walked by `CreateMove` for 70 s with turns at walls and a swaying view, then put back at its spawn), and
`stut_sampler.py` (load-speedup round 2's sampler with the four busiest other threads added: every 10 ms the main
thread's stack and theirs, module and return addresses, the console lines with the time they were read).
`analyze.py`, `spike_modules.py` and `thread_stacks.py` line the long frames up with the samples. The user's running
game was ended first with a console `quit`, as they allowed.

| Run | What | Result |
|---|---|---|
| r1 | cs_office_csgo | not mounted in the user's game; quit at the main menu (which made r2 run without the accelerator's hooks, below) |
| r2 | gm_csgoagency, the package as published | the accelerator's hooks "left out once"; 17 frames of 100 ms or more in the walk's first 70 s, 8.5 s in all, the longest 1.75 s |
| r3 | the same, hooks in | 16 frames of 100 ms or more, 4.9 s in all, the longest 0.87 s; ten of them, one every 3 s, the kept characters |
| r4 | the branch's package with ADRs 0326 and 0327 (`allow.local`), quit at the main menu | the marker left, as in r1 |
| r5 | gm_csgoagency, that package, after r4's quit; the second lap a tour of the whole map | the hooks kept, no kept characters made ready, the 3 s freezes gone; one frame of 10.8 s (the Workshop scan) and one of 1.3 s (the motion index prune), which led to ADR 0328 |
| r6 | gm_csgoagency, the package with ADR 0328's first version (both scans paced) | the scan's long frame gone (at most 14.5 ms of a frame); the prune, paced by ticks, about 30 frames of 40-100 ms over 3 s, which led to its listings |
| r7 | gm_csgoagency, the package with ADR 0328 as merged (the prune's listings) | see the results below |

## What froze the first minute

**The kept characters, one every 3 s.** Since ADR 0238 (2026-11-16, the second load speed-up round) a game a player
hosts made the memory profile's kept characters ready once the map ran: the first 5 s after the host's catalog
request, then one every 3 s. In the user's game that was ten characters, 15 entries, 3.4 GiB of material archives,
and in r3 the long frames came at +3.3, +6.2, +9.3, +12.3, +15.3, +18.2, +21.3, +24.5, +27.2 and +30.5 s of the walk
(130-500 ms; in r2, without the accelerator's hooks, 170-810 ms), ending with the Hotloader's line "Saved characters
ready while the map runs: 15 entries (10 characters) in 2.4 s" (its server Lua alone). In each of them the main
thread read the character's files and converted its textures (`filesystem_stdio.dll`, `materialsystem.dll`), and the
material system's queued render thread waited in the Remix runtime (212 of its 236 samples in a wait under
`d3d9.dll`). Making a character ready mounts its archives and precaches its model on the server; in a game this
computer hosts that loads every material and texture of the model at once.

The Model Hotloader writes uncompressed textures: in one character's 1.3 GB `materials-v5.gma`, 2048 x 2048 textures
of 22,369,700 bytes (RGBA8888 with mips), 4096 x 4096 of 89,478,564, and single textures of 178,957,052,
357,914,020 and 521,761,280 bytes. A single one of those does not fit a frame, so the work could not be spread over
frames. The user chose among three ways (first use, in the map's load, while the player stands still) "When first
used". The ADR has the alternatives.

**A quit from the main menu cost the next start its load accelerator.** The accelerator leaves its hooks out once
after a start that ended before a map had loaded with them, a guard against a crash or hang its hooks might cause in
a first load. A quit from the main menu ends a start that way too. r1 quit at the menu, and r2 printed "file lookups
are GMod's own: left out once". Against r3, the same map with the hooks:

| gm_csgoagency | r2, hooks left out | r3, hooks in |
|---|---|---|
| map command to the client's Lua | 20.8 s | 10.4 s |
| map command to the load overlay's end line | 58.7 s | 29.2 s |
| frames of 100 ms or more in the walk's first 70 s | 17, 8.5 s, longest 1.75 s | 16, 4.9 s, longest 0.87 s |
| file lookups answered from memory | none | 3,824,308 |
| the Hotloader's Workshop scan, one frame | 1,098 ms | 244 ms |

In r2's long frames 34 % of the main thread's samples were Windows file calls that `filesystem_stdio.dll` makes and
the loader's own import hook in `wsock32.dll` passes on unchanged (it only redirects the package's prepared reads;
`loader/proxy/modules.cpp`): the lookups the accelerator answers from memory when its hooks are in. The loader's
`status.json` already says how the previous start ended (`previous_session`, "clean" for r1's quit), and the module
now reads it.

**Two scans that looked at every file in one frame.** r5, with the first two fixes, had one frame of 10.8 s 13 s into
the walk. The lag report named it (`Think "MMDHL.WorkshopScan"`, worst 10,701 ms; 1,098 ms in r2, 244 ms in r3): the
Model Hotloader's Workshop scan, which a second after `InitPostEntity` checks each file of every Workshop-provided
model, a size (`complete`) and then a time (`verify`), about 2,000 looks in the user's library. The scan ran as a
coroutine, but its reconciliation never yielded. In r5 952 of the frame's 1,016 main-thread samples were one Windows
file call each on `data/mmd_hotloader/textures/<hash>.png`: 790 textures of 452 of the 529 models, about 10 ms a
file. r5 was the first map after the branch package's deployment; why the disk answered a hundred times slower than
in r3 is not proven (an antivirus scan of files it has not seen since new definitions fits). r5 also had one frame of
1.3 s 40 s into the walk: the Character Motion Importer's `MMDVMDNPC.PruneStaleIndexes`, which 30 s after the server's
start checks that every built motion's file still exists, in one tick (`data/mmd_vmd_npc/built/*.json`). Both were
made to yield once they had used 4 ms of the frame (ADR 0328). In r6 that held for the scan (at most 14.5 ms of a
frame, 5.6 ms of an average one over the lag report's minute) and not for the prune: a look took 10 ms or more, the
server ticks about twice a client frame there (`-tickrate 120`), and each tick did its one look, so the prune made
about 30 frames of 40-100 ms over three seconds, 4-7 of each frame's 10 ms samples in file calls on
`data/mmd_vmd_npc/built/*.json`. Its 107 built motions and 256 motions' metadata cost one to four looks each. The prune
now lists each folder once (`file.Find`) and looks the entries up in the listings.

**Also in the first seconds, not changed.** The RTX fixes' final model reload 1 s after `InitPostEntity`
(`cl_rtx.lua` `FinalModelReload`: queued rendering off for four frames and every model's hardware data flushed, so
models loaded before the fixes' VTX hooks take their RTX form) was one frame of about 0.9 s in r3 and 1.7 s in r2, at
the very start of play, often still under the load overlay. Listed under open items.

**Walking into new places.** r5's second lap put the player at 39 places spread over the map (its own entities'
positions, nearest next) and turned the view round once at each: no frame of 100 ms or more, 61 frames of 40-99 ms,
about 1.5 a place. First sight of a place costs a small bump, not a freeze.

## The fixes

- **ADR 0326, the Model Hotloader** (`packages/model-hotloader/mmd_hotloader/lua/mmdhl/actors.lua`, `sharing.lua`):
  `mmdhl.RestoreActors` makes the chosen characters ready at the map's start only on a dedicated server
  (`mmdhl.readiness.Hosted()` false); in a hosted game every entry is published from metadata and loads at its first
  use. The queue (`R.HostReady`, `R.WarmNext`, the `MMDHL.WarmCharacters` timer, the 90 s fallback) and the host's
  catalog request that started it are gone; `R.Apply` (the warm overrides' change callback) acts only on a dedicated
  server; `Describe()` reports `hosted`. The console line: "Saved characters: none made ready ahead in a game this
  computer hosts (memory profile high), 320 load when first used." The guide (Spawning; The memory profile) and Start
  here's memory line say that a dedicated server keeps characters ready, in seven languages (six texts changed or new
  in each catalog). The player README (`dist/README-native-loader.txt`) likewise.
- **ADR 0327, the load accelerator** (`fs_accel/hooks.cpp`, `fs_accel.h`): `previous_start()` reads this process's
  `garrysmod/data/native-loader/status.json` (`process_id` must be this process's), `ended_cleanly()` matches a
  `previous_session` with `reason` "clean" whose `time_utc` (that start's beginning) lies within 2 s before and 120 s
  after the marker's process was created, and `check_marker()` answers `Clean` for such a marker: the hooks go in. The
  modules rebuilt and imported with `tools/ci/repo_builds.py refresh` (`gmcl_nlfsaccel_win64.dll` 8f9377c5,
  `gmsv_nlfsaccel_win64.dll` d9945e09).
- **ADR 0328, the two scans** (`packages/model-hotloader/mmd_hotloader/lua/mmdhl/workshop.lua`,
  `packages/character-motion-importer/mmd_vmd_npc/lua/mmd_vmd_npc/sv_cache.lua`): `W.Scan` gives its coroutine a
  pacer (`ScanBudget`, 4 ms, also `mmdhl.workshop.ScanBudget`); `discover`, both realms' `W.Reconcile(fresh,pace)` and
  `complete` and `verify` before each file call it, and `W.Reconcile` walks a list of the keys. The prune runs as a
  coroutine stepped by `timer.Simple(0)` with `MMDVMDNPC.PruneBudget` (4 ms) of each tick, over lists of the keys, and
  looks each entry up in a listing of its folder (`listed_exists`: the built motions and the player's motions in
  `DATA`, the shipped motions under `data_static` in `GAME` only when an entry is not in `DATA`; names in lower case):
  three `file.Find` calls instead of about a thousand looks.

Tests: `tools/tests/test_mmd_lazy_load.py` (the harness's `server_hosted` replaces `server_host_ready`; the budget,
override, fallback and map-change scenarios run on a dedicated server; the override readies nothing in a hosted game),
`test_hotloader_library_refresh.py` (the catalog request starts nothing), `fs_accel/tests/test_loose.cpp` ("a start
the loader saw quit cleanly does not leave the hooks out": a gone process's marker with a clean, crash, unknown, late,
early and foreign record, no record), `test_hotloader_workshop_install.py` (`scan_paced`: 40 installed models on a disk
of 2 ms a look, paced in more than 100 steps of at most the budget and 5 ms with the same result, unpaced one step of
half a second; and the shipped scan hands its pacer on), `test_motion_skeletons.py` (`prune_listed`: 40 indexed built
motions, half gone, and 12 motions' metadata, in `DATA`, under `data_static` or gone, pruned over more than ten ticks
to exactly the ones whose files exist, with three folder listings and no file looked up by itself; the prune of
before fails it with 72 looks),
`tools/companion_i18n.py check` (985 texts in each language) and `test_companion_stability.py` (Start here's memory
line in its new wording, in every language).

## Results in the user's game

r7 ran the package as merged on gm_csgoagency: the first lap the same 70 s walk from the spawn, the second a tour of
39 places. r2 and r3 ran the published package (r2 without the accelerator's hooks), r5 the first two fixes with the
scans as they were, r6 ADR 0328's first version.

| Lap 1, the first 70 s of play | r2 | r3 | r5 | r6 | r7 |
|---|---|---|---|---|---|
| frames of 100 ms or more | 17, 8.5 s | 16, 4.9 s | 9, 14.1 s | 7, 1.4 s | 4, 0.95 s |
| the longest | 1.75 s | 0.87 s | 10.8 s | 0.36 s | 0.50 s |
| frames of 40 ms or more | 31, 9.2 s | 26, 5.5 s | 27, 15.1 s | 53, 4.4 s | 22, 1.9 s |
| the same after the first 10 s | 19, 4.2 s | 12, 2.2 s | 15, 13.0 s | 39, 2.7 s | 11, 0.6 s |

- In r7 every frame of 100 ms or more came in the first 2.1 s of play (500, 178, 172 and 102 ms): the RTX fixes'
  final model reload and the first frames (open items). After them no frame reached 100 ms, and from 10 s on there
  were 11 frames of 40-99 ms in a minute.
- The tour (lap 2, the first sight of each of 39 places): no frame of 100 ms or more in r5, r6 or r7; 61, 54 and 54
  frames of 40-99 ms, about 1.4 a place.
- The Workshop scan (r7's lag report): 5.3 ms of an average frame over the whole minute, the worst frame 46.2 ms (one
  slow look). r3: one frame of 244 ms; r5: one of 10.7 s.
- The prune: nothing of it in r7's samples (r6: about 30 frames of 40-100 ms). Its indexes still hold their 107 built
  motions and 256 motions' metadata, as after r6's prune, which looked each file up; 106 of the 256 are motions that
  add-ons ship, which a listing that missed them would have dropped. No error line.
- Frames a second are not compared: r3's walker fell out of the map 7 s in, and r6 and r7 carried the paced Workshop
  scan through the whole lap (r7: 51.5 a second in lap 1, 54.0 in the tour, 116-117 standing still afterwards).

## Not tested, limits

- The walk is a weak test of "walking around": in r2 the random walk stayed on one floor near its spawn, in r3 it fell
  out of the map 7 s in. r5's second lap replaced the retrace with a tour of up to 50 places over the whole map, the
  view turning round once at each (see the results).
- A dedicated server's path is tested by the harness only; no dedicated server was run.
- The first use of a character now costs what its making ready cost: 0.15-0.8 s for the user's kept characters,
  more for a larger archive. Not measured in this round.
- The load times of r5 are not comparable with r3: r4 and r5 were the first starts of a newly deployed local package,
  as were r6 and r7.
- r7's samples did not catch the prune (a few listings are too short for a 10 ms sampler). That it ran is inferred
  from its timer, the missing error line and its unchanged indexes.
- One map, one computer (Ryzen 9 9950X3D, RTX 5090), the game on a hidden desktop without focus.
- `tools\test.ps1 -Config Release` passed on the final commit. A first run had `nl_loader_update_bin`'s "interrupted"
  scenario fail once (exit 72: the test's stand-in game found the update window's button enabled before the window's
  text named the files); it passed alone and in the second run. A race in the loader's test, which this round does
  not touch.

## Open items

- The RTX fixes' final model reload at the start of play (about 0.9 s with the accelerator): it could run before the
  load overlay ends, or flush only the models loaded before the fixes' hooks.
- The first frames after the map shows (2.2-2.8 s and about 1 s in every run, before the walk began): the end of the
  load (the client's Lua starting, `RTXReady_MaterialFixer`, the lights of the map, the first draws), under the load
  overlay. Not looked into in this round.
- The Model Hotloader's uncompressed textures (up to 522 MB a texture) make every first use of a large character a
  freeze of a second or more; compressed textures would cut it, at a cost in quality and a conversion of the library.
- The Model Hotloader's Workshop scan still looks at each file of every Workshop-provided model at each start, about
  2,000 looks. Paced, that is no freeze, but in a start whose looks are slow (r6, r7) it took 5.3-5.6 ms of an average
  frame for over a minute. Looking only at the files of Workshop items that changed since the last scan would cut it; that
  changes what ADR 0278's checks find (a file replaced or removed by hand), so it is the user's decision.

## Evidence

In the worktree `out/worktrees/stut` (not tracked): `out/stutter/runs/r1-baseline` to `r7-agency-listed` (each with
`samples.jsonl`, `console.log` from the run's offset, `run.json`, `remix-dxvk.log`, `status.json`, `loader.log`,
`lag_report_*.txt`), `out/stutter/runs/*/analysis.txt`, the driver's output `out/stutter/r*-driver.out`, the tools in
`out/stutter/tools`, and the package built for r7 in `out/stutter/gma2` (r4-r6's was removed).
