# 0327. A clean quit before a map keeps the load accelerator's hooks

- **Status** Accepted 2026-12-03: found while measuring the user's report of the same day (ADR 0326); a fix of the
  accelerator's own safety rule, no change of what it does.
- **Scope** The RTX package's load accelerator module (`fs_accel/hooks.cpp`, `fs_accel.h`; the part
  `load-accelerator`, both `gmcl_` and `gmsv_nlfsaccel_win64.dll`). No loader change: the module reads the
  `status.json` every loader since 0.11.0 writes.
- **Amends** [0140](0140-the-load-accelerator.md)'s start-up marker (as kept since R26): which ended starts leave the
  hooks out once.

## Context

The accelerator answers Garry's Mod's failed file lookups in the loose add-on folders from directory listings. A
marker file (`garrysmod/data/nativeloader/load_accel_pending.txt`, the process's id and creation time) is written just
before its hooks go in and removed once a map has loaded with them. A start that finds the marker of a process that is
gone leaves the hooks out once: if the hooks had made a start crash or hang during its first load, the next start
must not do the same.

A quit from the main menu, with no map loaded, also leaves the marker. In the user's game on 2026-12-03 a start that
quit at the main menu made the next start run without the hooks ("file lookups are GMod's own: left out once"), and
that start's numbers, against the same map started with the hooks:

| gm_csgoagency, the user's game | hooks left out | hooks in |
|---|---|---|
| map command to the client's Lua | 20.8 s | 10.4 s |
| map command to the load overlay's end line | 58.7 s | 29.2 s |
| frames of 100 ms or more in the first 70 s of a walk | 17, 8.5 s in all, the longest 1.75 s | 16, 4.9 s in all, the longest 0.87 s (most of them ADR 0326's) |
| file lookups answered from memory in that start | none | 3,824,308 |

The main thread's samples in those long frames were Windows file calls through `filesystem_stdio.dll`: lookups the
accelerator answers from memory when its hooks are in.

The loader already knows how the start before this one ended: since loader 0.11.0 (ADR 0063, ADR 0083) `status.json`
holds `previous_session` with its `reason` ("clean" for a quit, "crash", "unknown", ...) and `time_utc`, the time that
start began, and `process_id`, this start's process.

## Decision

When the marker's process is gone, the module reads `garrysmod/data/native-loader/status.json`. If its `process_id`
is this process's, its `previous_session.reason` is "clean", and that start's `time_utc` lies within 2 s before and
120 s after the marker's process was created, the marker is that clean start's: the hooks go in, and the marker is
replaced by this start's as usual. Anything else (no status file, another process's, another reason, another start's
time) leaves the hooks out once, as before.

`previous_start` and `ended_cleanly` hold the rule, `check_marker` returns `Clean` for such a marker; tested in
`fs_accel/tests/test_loose.cpp` against a gone process with each kind of record.

## Consequences

- A quit from the main menu no longer costs the next start its accelerator, and with it about half of that start's
  first map load and much of the first minute's smoothness (the table above).
- A crash, a hang ended by force, a start whose loader recorded no ending, and a start that is not the marker's keep
  the old rule.
- With loader 0.16.0 and with 1.0.4 alike: both write `previous_session` and `process_id`.

## Alternatives considered

- **Clearing the marker when the process exits normally** (`DLL_PROCESS_DETACH` during `ExitProcess`): a crash
  handler may also exit through `ExitProcess`, which would clear the marker of a crash. The loader's exit observer
  already tells the two apart from outside the process.
- **Clearing the marker at the main menu after some seconds**: most lookups happen in a map's load, so a menu proves
  little about the hooks (the reason the marker waits for a map).
