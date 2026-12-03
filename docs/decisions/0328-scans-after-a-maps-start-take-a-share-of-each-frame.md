# 0328. Scans after a map's start take a share of each frame

- **Status** Accepted 2026-12-03: found while measuring the user's report of the same day (ADR 0326); no change of what
  the scans find or decide, so no decision of the user's was needed.
- **Scope** The RTX package's Lua: the Model Hotloader's Workshop scan (`packages/model-hotloader`,
  `mmdhl/workshop.lua`) and the Character Motion Importer's stale-index prune (`packages/character-motion-importer`,
  `mmd_vmd_npc/sv_cache.lua`). No native module, loader or runtime change.

## Context

Measured in the user's game on gm_csgoagency ([first-minute-stutter-report.md](../handover/first-minute-stutter-report.md)),
two jobs that run once after a map's start looked at a file for each entry of a long list in a single frame:

- **The Model Hotloader's Workshop scan** (`W.Scan`, 1 s after `InitPostEntity`): its discovery reads the Workshop
  packages, and its reconciliation (`W.Reconcile`) checks each file of every Workshop-provided model, a size
  (`complete`) and a time (`verify`): about 2,000 looks in the user's library. The scan already ran as a coroutine, but
  the reconciliation never yielded. One frame of 1,098 ms without the load accelerator's hooks, 244 ms with them, and
  10,701 ms in a start whose disk answered slowly (the lag report's `Think "MMDHL.WorkshopScan"`; the main thread's
  samples in Windows file calls on `data/mmd_hotloader/textures/<hash>.png`, 790 textures of 452 models).
- **The Character Motion Importer's stale-index prune** (`MMDVMDNPC.PruneStaleIndexes`, 30 s after the server's start):
  a `file.Exists` for every built motion's header and every motion's metadata in one tick, 1,319 ms in the same start
  (`data/mmd_vmd_npc/built/*.json`).

How long one look takes depends on the disk, Windows' file cache and the antivirus' scan of a file it has not seen
since its definitions changed; the number of looks grows with the library. A bound on the looks a frame may do holds
whatever the disk does.

A first version paced both jobs alike. Its run in the user's game (r6 in the report) showed the bound holding for the
scan (at most 14.5 ms of a frame) and not for the prune: a look took 10 ms or more there, the server ticks about twice
a client frame, and each tick's share went over by its one look, so the prune made about 30 frames of 40-100 ms over
three seconds.

## Decision

Both jobs yield once they have used 4 ms of the frame or tick (the Hotloader's `ScanBudget`, exported as
`mmdhl.workshop.ScanBudget`; the importer's `MMDVMDNPC.PruneBudget`) and go on in the next:

- `W.Scan` gives its coroutine a pacer; `discover` and both realms' `W.Reconcile` call it between packages and models,
  and `complete` and `verify` before each file they look at. `W.Reconcile` takes its models from a list of the keys,
  so a model provided between two frames waits for the next scan. Called from outside a scan (a restore of deleted
  models), `W.Reconcile` runs at once, as before.
- The prune runs in a coroutine stepped by `timer.Simple(0)`; its checks take entries from lists of the keys and skip
  an entry another call removed meanwhile. It looks no entry's file up by itself: it lists each folder its entries
  name once (`file.Find`; the built motions, the player's motions in `DATA` and, only when an entry is not there, the
  shipped motions under `data_static` in `GAME`) and looks the entries up in those listings, names compared in lower
  case. Three listings instead of one to four looks for each entry: 107 built motions and 256 motions' metadata in the
  user's game, about a thousand looks.

The outcome of either job is what it was: the tests run the scan unpaced and paced against the same files, and the
prune against files that are there, gone, and shipped.

## Consequences

- The scan takes as many frames as its looks need (about 2,000 looks of 0.1-10 ms each: from about a second to tens of
  seconds), at about 4 ms of each frame, instead of one frame of that length. A model the scan would queue for
  repair or update is queued correspondingly later, and the library reflects the scan's result when it ends, as it
  did after the one long frame. In r6, a start whose looks were slow, it took 5.6 ms of an average frame for the whole
  minute the lag report covered.
- The prune costs a few listings and finishes in a tick or a few; nothing reads the index while it runs differently
  than before. A name that differs from its entry's only in case counts as there; a stale entry is never served
  (both lookups check the live file), so the worst case is an entry kept.

## Alternatives considered

- **Fewer looks for the scan** (trusting the recorded times, skipping the sizes, or the files of a Workshop item that
  did not change): changes what the scan detects (a file replaced by hand with the same time, or removed), which ADR
  0278 relies on. Left for a decision of the user's; listed in the report's open items.
- **A native file walk off the main thread**: the scan's decisions need the game's file system paths (`DATA`, `GAME`)
  and its Lua state; a budget keeps them as they are.
- **The prune paced alone**, as first built: bounded by one look a tick, not by its budget, on a disk that answers
  slowly (above).
