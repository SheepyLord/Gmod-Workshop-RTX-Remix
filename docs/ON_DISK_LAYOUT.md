# On-disk layout (game side)

## R6 memory diagnostics

The generated main-menu view reads the current start's `status.json` and latest `memory.json`
through a bounded, read-only Lua bridge. Status and menu data also carry the same `session_token`
as the memory snapshot; both PID and creation time must match. Other-process/malformed records are
ignored. Commit data older than 30 seconds (or over five seconds in the future) never warns. The
warning appears only before the first map and is remembered for this start in menu Lua, without a
new on-disk preference or any page-file/settings change. Failure summaries and the warning follow
the panel's seven languages. A missing evidence folder is displayed explicitly as unavailable.

| Path relative to the game root | Meaning |
|---|---|
| `native-loader/logs/memory.csv` | Current UTC/byte CSV history; a background worker samples immediately after evidence collection, then every ten seconds. |
| `native-loader/logs/memory.1.csv` | Previous segment. Each segment holds at most 360 samples (one hour) and 256 KiB: about one to two hours across both files. |
| `native-loader/logs/memory-index.json` | Schema marker `native_loader_memory: 1`, sizes and SHA-256 for `active` and `rotated` files. Hash checks protect edited/unowned CSVs. One extra flushed row or an interrupted rotation can recover after a crash. |
| `native-loader/backup/edits/memory-<SHA-256>.csv` | Exact recovered content beyond the last receipt, preserved before adoption because a valid extra row might be a user edit. Not automatically deleted by history rotation. |
| `garrysmod/data/native-loader/memory.json` | Latest-only system commit snapshot: schema 1, current-process `session_token` (PID plus process creation FILETIME), `time_utc`, `commit_total`, `commit_limit`, `warning`. Used by the home-menu warning; overwritten atomically. No process/GPU counters or history. |

CSV columns are `time_utc`, `private_bytes`, `working_set_bytes`, `system_commit_bytes`,
`system_commit_limit_bytes`, `available_ram_bytes`, `gpu_local_usage_bytes`, `gpu_local_budget_bytes`,
`gpu_nonlocal_usage_bytes`, `gpu_nonlocal_budget_bytes`. Timestamps use ISO 8601 UTC with milliseconds;
all counters are bytes. A missing/failed counter is an empty CSV field. GPU counters are this process's
DXGI node-0 usage/budget on the largest NVIDIA adapter, or the largest available hardware adapter
when there is no NVIDIA adapter. These are not Remix's resource-category counters (T3's `vram.csv`).

Optional config: `"diagnostics": {"memory_telemetry": "off"}` disables process/GPU queries and CSV
history writes. Default is `"on"`; another value or type uses on with an activation note, and an
unknown diagnostics key is an error.
The independent latest system commit observation remains available for the warning, without
retaining history. The loader's global off switches, missing/invalid config and `enabled: false`
start neither history nor the warning observer. No game/config/page-file changes, uploads or new DLL
import dependencies. Existing diagnostics stay on uninstall. Locked, edited or unrecognized CSV
history is kept. Transient sharing/access errors skip that sample and retry at the next interval;
edited or unrecognized history stops recording for that process. The menu commit snapshot continues.

## R6 local session evidence

[ADR 0063](decisions/0063-local-session-evidence-and-memory-telemetry.md) adds:

| Path relative to the game root | Meaning |
|---|---|
| `native-loader/logs/session-start.json` | Schema 1: last bootstrap start's `start_filetime` (Windows 100 ns epoch), `time_utc`, `process_id`; the next start uses it to exclude older crash files. On the first R6 start, `loader.log.1`'s `startup_filetime` is the fallback. With neither record, existing bounded evidence is kept conservatively. |
| `native-loader/logs/sessions/<UTC>-<PID>-<reason>/` | Local copies, preserving each source's relative path; `evidence.json` lists their sizes and SHA-256. Only complete unchanged archives are retention-owned: newest five, at most 200 MiB including receipts. Edited copies, added files, links and unrecognized folders stay outside automatic cleanup. |
| `native-loader/logs/gpu/` | T1's optional Aftermath destination; collected recursively to two directory levels. The collector never deletes the originals. |

The collector reads at most 256 KiB of the old Remix log to classify it, then copies the full log
on a worker before permitting runtime load. An oversized/unavailable log falls back to its bounded
tail. Dump files are streamed and skipped if locked or over the remaining byte limit. At most 256
crash sources are considered; source timestamps must fall between the previous and current starts.
`last_gpu_crash.json` is optional, bounded to 64 KiB and subject to the same freshness rule.
Memory CSV tails are supporting evidence, never themselves a crash indication. Source files are
opened with read/write/delete sharing and never changed, moved, deleted or uploaded.

Startup status adds `previous_session` (R6 I5):

```json
{"reason":"device_lost","time_utc":"2026-10-31T01:02:03.000Z","folder":"native-loader/logs/sessions/2026-10-31T020304.000Z-123-device_lost"}
```

`time_utc` identifies the previous start (empty if unavailable); `folder` is empty if nothing was
saved. Reasons are `device_lost`, `cs_exception`, `allocation_failed`, `out_of_memory`, `crash`,
`clean`, `unknown`. Specific failures override generic exceptions/exit markers. The runtime has
no general normal-shutdown marker, so an ordinary unmarked exit stays `unknown`; only its deliberate
`RTX: Terminating application` path is recognized as `clean`. This classification does not establish
the cause of a GPU fault. These local logs/archives stay when packages are uninstalled.

The old-install migration is the narrow exception to the untouched-depot rule: recognized legacy
edits are archived and restored to verified stock bytes before the shipment is activated
([ADR 0042](decisions/0042-legacy-remix-migration.md)). Root rtx.conf/dxvk.conf from that installation
are archived too. user.conf and custom configs stay; unrelated D3D proxies do not trigger migration.

What the loader adds to a Garry's Mod install. Everything except `bin\win64\winmm.dll` is created
by the loader. Package files are journaled; the receipt, config, logs and status are explicit control
and reporting files with their own cleanup rules.

```
GarrysMod\
├─ bin\win64\winmm.dll                     the bootstrap (installed by the user or install-loader.ps1)
├─ native-loader\
│  ├─ config.json                          user policy: allowlist, switches, options (the user writes it)
│  ├─ state.json                           journal (schema 1, below): what the loader placed, with SHA-256
│  ├─ lock                                 held open by the deployer that is running (one at a time)
│  ├─ disable                              optional empty file: loader stays a pass-through
│  ├─ packages\<id>\<version>_<gen>\...    payload folders, never changed once placed, e.g.
│  │                                         ...\rtx-remix-runtime\1.6.1+gmod.20261025_3\runtime\d3d9.dll
│  ├─ staging\<transaction>\...            extraction in progress (deleted at the end of every run)
│  ├─ backup\<gen>\<path>                  root files generation <gen> replaced or removed: the
│  │                                         previous generation's copies, kept for rollback (none for a
│  │                                         package whose Workshop item was unsubscribed, ADR 0025)
│  ├─ backup\originals\<path>              loader 0.6.0: what was at a package's path before the loader
│  │                                         took it over; put back once no generation names the path,
│  │                                         and at uninstall (journal `originals`, ADR 0035)
│  ├─ backup\edits\<transaction>\<path>    loader 0.6.0: changed copies of the loader's files that the
│  │                                         package's copy replaced; never deleted by the loader (ADR 0035);
│  │                                         R19: backup\edits\<transaction>-<n>\ when that place is taken
│  ├─ backup\legacy\<transaction>\...    loader 0.8.0: archived prior Remix files plus manifest.json
│  │                                         with original paths, sizes and SHA-256; kept after uninstall
│  ├─ backup\render-guard\<file>.<n>      loader 0.10.1: a changed early render guard cache file, moved
│  │                                         aside before the view is written again; never deleted (ADR 0056)
│  ├─ bootstrap-install.json               the bootstrap's install receipt (install-loader.ps1); its
│  │                                         `original` holds the SHA-256 of a kept foreign winmm.dll/.pdb
│  ├─ original\winmm.dll, winmm.pdb        a winmm.dll that was there before install-loader.ps1 (another
│  │                                         mod's), put back by its -Uninstall (ADR 0035)
│  ├─ session_cvars.json                   M5: the user's archived values of the RTX session variables,
│  │                                         kept until a start without RTX has put them back
│  ├─ remix\non-nvidia.conf                loader 0.5.0: written at each RTX start on a computer without an
│  │                                         NVIDIA GPU: Remix's automatic preset (ADR 0030)
│  ├─ remix\dxvk-<n>.conf, rtx-<n>.conf     loader 0.6.0: copies of the package's Remix layers, written at
│  │                                         each RTX start from the checked payload; the runtime reads
│  │                                         these (ADR 0036)
│  ├─ remix\memory.conf                    loader 0.13.0: written at each RTX start: the memory profile's
│  │                                         two D3D9 budgets for the runtime (ADR 0101)
│  ├─ reshade\                             loader 0.5.0: ReShade's base folder in RTX sessions (ADR 0028):
│  │                                         ReShade.ini, presets, ReShade.log; made once from
│  │                                         the bin or root INI, then the user's (never journaled)
│  └─ logs\loader.log                      start-up step log (rotated)
├─ rtx-remix\mods\<mod>\...                root files from packages (journaled)
├─ rtx.conf, dxvk.conf, user.conf          the user's own Remix configs (top layers; never overwritten)
├─ bin\win64\d3d9.dll, ReShade.ini, ...    a ReShade the user set up for Direct3D 9: never written; RTX
│                                            sessions bind the runtime's d3d9.dll instead (ADR 0028)
└─ garrysmod\
   ├─ lua\bin\gmcl_*_win64.dll             binary modules from packages (journaled)
   ├─ addons\<addon>\...                   M5: Lua add-on folders from packages (journaled)
   ├─ cfg\nativeloader_session.cfg         M5: generated each RTX start that has session variables
   ├─ cfg\nativeloader_restore.cfg         M5: generated at the start without RTX that puts them back
   ├─ data\<folder>\...                    M5: create-only seed data from packages (journaled)
   ├─ data\native-loader\status.json       atomic report of each active bootstrap start (M4)
   ├─ data\native-loader\rtx-session.txt   R19: held (delete-on-close) by an RTX start until the game exits
   └─ data\native-loader\session.json      M5: patch sets applied or skipped, overridden loads
```

`nlctl uninstall` (or [`uninstall-loader.ps1`](../tools/uninstall-loader.ps1.md)) removes everything
the journal lists, puts back the originals it kept (one whose place is taken stays, with a note), then
removes the journal and the lock. `backup\edits` stays: the player's changed copies. `config.json`, the receipt and the logs stay
unless `uninstall-loader.ps1 -RemoveConfig` removes them too. `native-loader\reshade` holds the
user's ReShade settings for RTX sessions: both keep it, and `-RemoveConfig` lists it as kept.

`-RemoveConfig` also removes the folders left empty, and `native-loader` itself if it is empty. A
payload file the user changed (which uninstall leaves in place) stays, and is listed. How the deployer
changes these files is [ADR 0007](decisions/0007-transactional-deployment.md).

Packages never write `garrysmod\cfg` ([ADR 0014](decisions/0014-r1-hardening.md)). The two generated
cfgs below are the bootstrap's own.

M4 also removes `garrysmod/data/native-loader/status.json`, its generated per-PID temporary files,
and that data folder if empty. Other files in the data folder are preserved. Bootstrap off switches
remain pure pass-through and do not update the status file; compare its PID/time to the current game.

## config.json (schema 1)

The optional `"workshop": {"account": ...}` setting says whether the signed-in Steam account's own subscriptions decide which Workshop packages a start uses. `"auto"`, the default when the section or key is absent: when the account and its list can be read, a Workshop item is used only when it is enabled for that account, and one switched off or not listed is withdrawn with a rollback copy; when they cannot be read (Steam closed, a list being rewritten, an unfamiliar Steam client), the start behaves as 0.16.0 and says why in its report and log. `"required"`: the same, but when they cannot be read no Workshop package is activated, installed, updated or removed in that start. `"off"`: always 0.16.0's shared Workshop record. Other values and unknown keys are errors. Local archives and development folders retain their explicit permissions. [ADR 0313](decisions/0313-workshop-packages-follow-the-signed-in-account.md)

Implemented by `nl::config` (`loader/core/src/config.cpp`). Check what the loader would do with
`nlctl plan <game root>`.

```json
{
  "schema": 1,
  "enabled": true,
  "allow": {
    "workshop": ["3600000000"],
    "local": ["garrysmod/addons/rtx-remix-runtime.gma"],
    "dev_folders": ["D:/dev/rtx-remix-runtime"]
  },
  "remix": { "enabled": true, "reshade": "auto" },
  "patch_sets": { "require_insecure": true, "allow_rtx_render_patches": true }
}
```

| Key | Default | Rule |
|---|---|---|
| `schema` | required | the integer `1` |
| `enabled` | `true` | `false`: startup skips deployment and activation, leaving deployed files in place |
| `allow.workshop` | `[]` | Workshop item ids **as strings** (large numbers lose digits in some editors), no repeats |
| `allow.local` | `[]` | `.gma` / `.bin` archives, relative to the game root or absolute |
| `allow.dev_folders` | `[]` | unpacked package folders (with `native/manifest.json`), relative or absolute |
| `allow.subscribed_content` | `true` | content-only packages from every subscribed Workshop item, without listing them ([ADR 0027](decisions/0027-content-packages-from-any-subscription.md)); `false` turns that off |
| `remix.enabled` | `true` | `false`: runtime packages stay planned but no runtime is loaded (vanilla rendering) |
| `remix.reshade` | `"auto"` | Use the RTX copy first. Otherwise check `bin\win64\ReShade.ini` and, for a root executable, the INI beside it. `"on"` can start fresh. `"off"` disables the layer. A conflicting `[INSTALL] BasePath` or unreadable profile leaves the layer off. [ADR 0592](decisions/0592-reshade-startup-and-layer-observation.md) |
| `patch_sets.require_insecure` | `true` | general in-memory patch sets (M5) only with `-insecure`; the exact RTX rendering exception below is separate |
| `patch_sets.allow_rtx_render_patches` | `true` | loader 0.9.0: allow only the seven fingerprinted rendering recipes owned by `gmod-rtx-remix` without `-insecure`; `false` disables this exception, and from loader 0.10.1 RTX then starts only where the general gate lets the recipes apply ([ADR 0056](decisions/0056-guard-and-startup-fallbacks.md)) |
| `workshop.account` | `"auto"` | loader 1.0.4 ([ADR 0313](decisions/0313-workshop-packages-follow-the-signed-in-account.md)): `"auto"` the signed-in account's list decides when it can be read, else 0.16.0's shared Workshop record for that start; `"required"` the list decides, and when it cannot be read no Workshop package is activated, installed, updated or removed that start; `"off"` 0.16.0's shared record, the account never read |
| `performance.processor_set` | `"off"` | loader 1.0.4 ([ADR 0316](decisions/0316-an-optional-processor-set-for-the-game.md)): `"one-cache"` asks Windows once to prefer the cores of one last-level cache; `"off"` leaves scheduling to Windows |
| `load_accelerator.without_rtx` | `false` | loader 1.0.4 ([ADR 0318](decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)): `true` lets a start with `remix.enabled: false` grant the verified load accelerator |

Loader 0.16.0 rejects a config with the `workshop`, `performance` or `load_accelerator` section as unknown keys:
leave them out of a config used with it.

The rendering exception requires the existing native allowlist and active RTX session. Its
fingerprints bind each complete reviewed patch group, including module, names, find/replace bytes,
offsets and order; changing or adding a patch cannot inherit the exception. Keep
`require_insecure: true` to retain the general gate. To opt out, set
`"allow_rtx_render_patches": false` inside `patch_sets` without changing that gate. The renderer
crashed without these recipes, so with the exception off and the gate closed (no `-insecure`) the
loader 0.10.1 start stays vanilla and reports why (activation `failed`). Both values must
be JSON booleans; unknown keys or a string such as `"false"` invalidate config. This does not grant
community scripts extra permissions or change `sv_allowcslua`. See
[ADR 0052](decisions/0052-scoped-rtx-multiplayer-bootstrap.md).

A fixes build that carries the companion declares `requires_loader: ">=0.10.0"`: the companion's V2
render guard needs the loader's early view (ADR 0054), and 0.10.0 also has the verified multiplayer
helper's loader side. An older loader refuses that package instead of launching without them. The
requirement follows the companion, not the helper option: a fixes build without the companion
(which cannot carry the helper either) keeps the older >=0.2.0 minimum
([ADR 0056](decisions/0056-guard-and-startup-fallbacks.md)). Updating only the Workshop payload
cannot update the installed `winmm.dll`.

- `allow` is the native-code allowlist ([ADR 0003](decisions/0003-native-trust-allowlist.md)).
  Without a config file nothing is allowlisted and the loader does nothing.
- With a config file, the subscribed Workshop items are opened too, unless
  `allow.subscribed_content` is `false`. A package found there may hold only Remix mods and Lua
  add-ons ([ADR 0027](decisions/0027-content-packages-from-any-subscription.md)); one with native code
  is skipped until its item is listed in `allow.workshop`.
- Strict JSON; **unknown keys are errors** (a typo such as `"alow"` stops the loader instead of
  silently allowing nothing or something else). An invalid file leaves the loader inactive.
- Which allowlisted package wins when several qualify: [ADR 0006](decisions/0006-package-precedence-and-planning.md).

## state.json (schema 1)

Both startup routes and released loader 0.16.0 use the same schema. Two generations can name the
same private `payload` directory. Different version directories of one package can contain hard links
to identical files. Each generation records its own paths, sizes, SHA-256s and FILETIMEs. A staged
link becomes visible through the existing `move` intent. Rollback verifies its target, including the
private directory inventory, and retirement unlinks a name only after checking its contents. Root files
continue to use ordinary copies and backups. [ADR 0312](decisions/0312-faster-unchanged-starts-and-package-updates.md)

A version directory can end in an additional numeric suffix if a same-version reinstall finds a
preserved edit. Readers use the journal's `payload` value. The staging transaction number may
advance past a directory whose cleanup is blocked. Each `native-loader/staging/<transaction>/dir-claims/<step-index>`
is an empty reserved directory. Before publishing intent, the loader flushes `dir-claims/ids`,
with one 48-character ASCII record per `make_dir` step in intent order. Each record encodes the
eight-byte volume serial and 16-byte file ID in hexadecimal, or 48 hyphens for unavailable
identity. A no-replace rename places the reserved directory. On interruption, an unused slot,
unverified identity, or a missing receipt prevents the recovering loader from claiming a foreign
directory. If both ends of a file move exist, recovery preserves both. These files are private
staging data. The released schema-1 reader continues to see the original `make_dir` and `move`
operations and applies its original recovery rules. [ADR 0312](decisions/0312-faster-unchanged-starts-and-package-updates.md)

The intent and the commit record are written as before: a flushed temporary file moved over
`state.json` write-through. The `make_dir` and `move` steps between them are renames made durable in
batches: on NTFS a step's rename is not write-through, and the loader flushes every folder the
renames since the last flush changed (both folders of each) before a step that moves into, out of,
above or below a path an earlier unflushed step changed, and before the commit record. Between two
flushes the renames are therefore independent of each other, and an interruption, a power cut
included, leaves each step done or not done on its own, which is what recovery reads. On other
volumes (FAT32, exFAT, ReFS, network shares, or a volume that cannot say) every rename is also
write-through, as every move of loader 0.16.0 was. The journal's format and the steps it records are
unchanged. [ADR 0312](decisions/0312-faster-unchanged-starts-and-package-updates.md#durability-of-a-transaction)

The deployer's journal, implemented by `nl::journal` (`loader/core/src/journal.cpp`); `nlctl status
<game root> --json` prints it. Written only by the deployer, atomically (temporary file, flush,
rename). It is parsed as strictly as a manifest (unknown keys, unsafe paths and paths outside the
folders the loader manages are errors), and a journal that does not parse stops every deployer
command, which then changes nothing. Its paths follow the path rules of
[PACKAGE_FORMAT.md](PACKAGE_FORMAT.md), with one difference: they may be up to 4,096 bytes long,
because the loader puts its own folders in front of package paths.

| Key | Meaning |
|---|---|
| `schema` | the integer `1` |
| `loader` | the loader version that wrote it |
| `next` | number of the next transaction and generation (never reused) |
| `current` | the deployed generation, or `null`: `generation` (its number), `packages`, `files` |
| `previous` | the generation `rollback` returns to, or `null`; same shape |
| `previous_backup` | `native-loader/backup/<gen>`: where the previous generation's root files are that `current` replaced or removed; empty if none |
| `retired` | files waiting to be deleted, each only while it still matches its record; one that cannot be deleted yet (read-only, open elsewhere) stays for the next run |
| `originals` | loader 0.6.0, only when there are some: file records (`path` is where the file goes back; it is kept at `native-loader/backup/originals/<path>`) of what was at a package's path before the loader took it over; each goes back once no generation names its path and the path is free ([ADR 0035](decisions/0035-restore-automatically.md)) |
| `dirs` | folders the loader created; each is removed once empty |
| `hold` | after a rollback, the packages it rolled back from (`id@manifest_sha256`). While the plan (before any package is re-planned as broken) names exactly these, apply deploys nothing; the hold ends when it names anything else. `null`: no hold |
| `pending` | a transaction that has not committed, or `null`: `transaction`, `action` (`apply`, `rollback`), `steps` (`make_dir` / `move`, each with its hash); the next run undoes it |

A package record: `id`, `version`, `manifest_sha256` (the identity of that package version),
`source` (`dev_folder`, `local`, `workshop`), `location`, `payload` (its payload folder, or empty)
and `remix` (the manifest's `remix` section for the runtime, which M4 activates; else `null`).

A file record: `path` (relative to the game root, `/`-separated), `package`, `sha256`, `size`,
`mtime` (last write time when placed, FILETIME units) and `adopted` (`true`: the file was there
before the loader with the right content; the loader never deletes it, and takes it over as an
original once it changes or a new version differs, ADR 0035).

## Enhancement inventory and cache

`native-loader/enhancements/<manifest SHA-256>.manifest` keeps the original manifest.
Rollback can compare it with the physical files in `state.json`. The adjacent `.verified`
record contains a checksum and a digest of the selected ranges, manifest and source file
identity. A changed source requires fresh verification. Neither file authorizes an archive
or supplies its path. After commit, the loader can remove intact records no longer referenced
by either generation. Edited, linked or locked files and unknown temporary files are left alone.
The subscription itself stays under Steam's control. See [ADR 0595](decisions/0595-read-workshop-enhancements-in-place.md).

## Off switches (any one)

| Switch | Effect |
|---|---|
| Launch option `-nonativeloader` | Pure pass-through for this launch |
| Environment variable `NATIVE_LOADER_DISABLE=1` | Same |
| File `native-loader\disable` | Same, until the file is deleted |
| Delete `bin\win64\winmm.dll` and `bin\win64\wsock32.dll` (the released 0.16.0 has only the first) | Loader gone; deployed files stay inert until `uninstall-loader.ps1` removes them |

## status.json (schema 1, M4)

`deployment.enhancements` contains `archives`, `files`, `bytes` and `cache_hits` for the
verified selections. `activation.enhancements_active` is true only after the game commits
the readers. Counts can be nonzero even if RTX was disabled or activation rolled back.
`activation.reshade` also records `layer_path_override`, `disable_filter` and `high_integrity`
when preparing a layer. See [the diagnostic fields](decisions/0596-explain-unseen-vulkan-layers.md).

`status.json` lists the capability `account-subscriptions` only for a start that read and used the account's list. Each start records the account check and its reason in `deployment.notes` under `Workshop subscriptions:` (`known`, `not used` for an `"auto"` start that fell back to 0.16.0's policy, `unknown` for a `"required"` start that left the Workshop packages as they were, `off` or `not checked`). Each Workshop candidate gets a `Workshop item <id>:` line with the item's state and reason, including packages withdrawn this start. These lines carry the public item ID only. `nlctl status` shows the last start's lines and `nlctl plan` checks the current account. [ADR 0313](decisions/0313-workshop-packages-follow-the-signed-in-account.md)

Written by `nl::status` after the active main-game startup step, including vanilla outcomes caused
by missing/disabled/invalid config, no deployed runtime, RTX off, pending state or an activation
failure. It is not produced by Chromium helpers or an M1 off switch. An old status after an off
switch is deliberately stale. A new report uses `status.json.tmp-<PID>`, flushes it, then atomically
renames it over status.json; simultaneous instances cannot share a temporary filename.

**The RTX session marker (R19).** An RTX start also holds `garrysmod/data/native-loader/rtx-session.txt`
for the life of the game process, opened with delete-on-close and read sharing only; it contains
`session_token=<PID>-<creation FILETIME>`. Windows deletes it when the process ends, however it ends.
The companion's render guard installs from an "active" report of loader 0.14.0 or later only while the
marker exists, so a later start with an off switch never installs it from an older report. A start
without RTX deletes a marker no process holds (left by a power loss), and so does uninstall.

| Field | Meaning |
|---|---|
| `schema` | Integer 1; readers must recognize the schema before interpreting fields |
| `loader_version`, `utc`, `process_id` | Loader version, UTC startup timestamp and main game PID; identify stale reports |
| `capabilities` | Next loader: sorted names of what this start can do (`signed-render-recipes`, `account-subscriptions`, `accelerator-without-rtx`, `processor-set`, `self-update`); a missing array means none (loader 0.16.0). See [the reporting table](#render-recipe-reporting-after-the-signing-review) |
| `session_token` | `<PID>-<creation FILETIME>` of the game process; the engine guard, the client module and the accelerator's Lua compare it with their own process |
| `startup_elapsed_ms` | Startup through activation, before final report I/O; a diagnostic timing, not a frame benchmark |
| `deployment.outcome` | `skipped`, `deployed`, `unchanged`, `held`, `kept`, `failed` or `refused` |
| `deployment.reason`, `blocked_by` | Error/refusal text; `none`, `running_game` or `deployer_lock` for structured contention |
| `deployment.generation`, `recovered` | Current committed generation (0 if absent/unknown), and whether pending work was recovered |
| `deployment.change_count`, `operations`, `elapsed_ms` | Planned/applied change list count, all deployer filesystem operations, preparation/deployment duration; log/status writes are separate |
| `deployment.packages`, `notes`, `skipped` | Deployed package descriptions, retained-file/defer notes and `{package,reason}` records |
| `activation.outcome`, `reason` | `active`, `inactive` or `failed`, with a reason. `active` confirms the startup transaction, not successful later rendering |
| `activation.runtime` | `{id,version,folder,dll}`; absolute deployed paths when known, even with `remix.enabled=false`; empty strings if unknown |
| `activation.environment.requested` | Planned `{name,value}` assignments |
| `activation.environment.set` | Assignments retained in the final process; empty after rollback |
| `activation.environment.user_values_kept` | Original user values preserved; config lists remain as the final suffix after package layers |
| `activation.layers.rtx`, `dxvk` | Effective low-to-high layer lists, as the runtime reads them; missing/empty user config variables use the default root conf |
| `activation.layer_copies` | Loader 0.6.0, ADR 0036: `{copy,source}` for each package layer: the short copy in `native-loader/remix` the lists name, and the package's file it was written from. A copy that could not be written is not listed; its source is in the list instead, with a `session.notes` entry |
| `activation.launch_arguments.requested`, `added`, `already_present` | Missing planned tokens (the package's, then the loader's borderless window, [ADR 0018](decisions/0018-rtx-sessions-in-a-borderless-window.md)), retained additions, and existing user tokens/values such as `-dxlevel 95` or `-fullscreen` |
| `activation.launch_arguments.fallback_launch_options` | Exact missing options to supply manually after a refused swap; the loader never writes Steam settings |
| `activation.system_vulkan_path` | Retained System32 preload path, or empty when absent/undone |
| `activation.windows_error`, `missing_system_dependencies` | Win32/SEH code and missing System32 redistributable/Vulkan DLL names when preload fails |
| `activation.gpu_vendors`, `non_nvidia` | Loader 0.5.0, ADR 0030: the hardware graphics adapters' PCI vendor ids (DXGI; empty when not read or RTX is off), and whether none is NVIDIA, so `native-loader/remix/non-nvidia.conf` is in `layers.dxvk` |
| `activation.preloaded` | Loader 0.5.0, ADR 0030: absolute paths of the runtime's late bare-name DLLs (`amd_fidelityfx_vk.dll`, `cudart64_*`, `nvrtc64_*`, `nvrtc-builtins64_*`) loaded right after it; one that failed is a `session.notes` entry instead |
| `activation.reshade` | Loader 1.1.1 reports `requested`, `off` or `failed`. Older versions used `active` for a request. Also includes `reason`, `package`, `layer`, `layer_manifest`, `folder`, `settings` (`kept`, `migrated`, `fresh`), `presets`, `environment` (only the loader additions) and `notes`. For the later DLL observation see `session.json` below. |
| `activation.rolled_back`, `elapsed_ms` | Whether applied settings were undone, and activation duration |
| `errors` | Startup errors, JSON-escaped strings; empty on ordinary success/inactivity |

The M1 log header still proves entry timing. M4 appends `deployment.outcome`, `.generation`,
`.change_count`, `.operations`, `.elapsed_ms`, `.recovered`, `.blocked_by`, `.error`, repeated
`.skipped`/`.note`, plus `activation.outcome`, `.reason`, `.runtime.id/version/folder/dll`,
`.system_vulkan_path`, `.environment.set/user_values_kept`, `.layers.rtx/dxvk`, `.layer_copies` (0.6.0),
`.arguments.added/already_present`, `.fallback_launch_options`, `.windows_error`,
`.missing_system_dependencies`, `.preloaded` (0.5.0), `.rolled_back`, `.elapsed_ms`, repeated `error`, and
`startup.elapsed_ms` / `startup.complete`. Structured values use JSON on one key=value line.

Loader 1.0.4 also writes `wer.early=<outcome>` right after the config is read (Windows Error Reporting's
snapshots switched off for the process, [ADR 0314](decisions/0314-small-fixes-of-the-next-loader.md)), and the exit
observer appends `exit_observer.stopped=` to that start's log: `<module>+0x<offset>` when it can prove where the game
stopped, else `unavailable (<why>)`. The `capabilities` array is in `status.json` only.

## M5 session files

- `garrysmod/data/native-loader/session.json` is rewritten while a session with module hooks runs,
  each time the DLL-load watcher changes something. Its shape:

  ```text
  {"schema": 1, "utc": "<time written>", "process_id": ...,
   "session_token": "<startup token>" (when ReShade is requested),
   "reshade": {"layer_dll_seen": true|false, "layer_dll_mapped": true|false} (when observed by a watcher),
   "render_recipes": null | {"sequence", "key"},
   "render_recipe_not_applicable": [{"module", "label", "condition", "reason"}],
   "patches": [{"module", "name", "result", "reason", "observations",
                "missed_before_activation": true (only when true), "source": "manifest"|"signed-file",
                "label" (signed rows only)}],
   "overrides": [{"module", "requested", "loaded", "result": "redirected"|"failed", "windows_error"}],
   "hidden_addons": {"folders", "left_out", "search_hooks": [] | ["filesystem_stdio.dll (<n> imports)"]},
   "module_dependencies": {"modules", "loaded": [{"module", "loaded_first", "result", "windows_error"}]},
   "package_presentation": {"configured", "read", "hooks": [] | ["filesystem_stdio.dll (<n> imports)"]},
   "notes": [...], "hooked_modules": N}
  ```

  - Loader 1.1.1 includes the optional ReShade observation in sessions with a watcher when the
    loader requests the layer. Compare the PID and session token to `status.json`. Both booleans
    start false. `layer_dll_seen` remains true after a matching load, while `layer_dll_mapped`
    follows later loads and unloads. These record the packaged path only. Even a matching DLL
    can fail initialization. The console suppresses stale or inconsistent observations, including
    a report already more than 15 minutes old when a client starts. The files remain available
    in that case. See [ADR 0592](decisions/0592-reshade-startup-and-layer-observation.md).
  - The shape of `patches` changed with the signed render recipes
    ([ADR 0311](decisions/0311-render-recipes-from-a-signed-file.md)); loader 0.16.0 and earlier wrote
    one row per application (`module`, `name`, `result` `applied` or `skipped`, `reason`) and no
    `observations`. Now there is one row per prepared patch, written once its module was first seen:
    `result` and `reason` are the latest observation, `observations` counts every mapping of its module
    (a module unloaded and loaded again adds one), and a patch never observed has no row. A reader that
    counts rows counts patches, not loads; a reader of both shapes takes a missing `observations` as 1.
    `result` is `applied`, `skipped` (with a reason), `absent` (a signed pattern this build lacks),
    `unreadable`, `write-failed`, `cache-flush-failed`, `protection-restore-failed`,
    `missed-before-activation` or `not-recognised` (a module named like a signed target was mapped
    under a path the watcher could not match to the game's `bin/win64/<module>`; not patched).
  - `hidden_addons` is filled in sessions without a runtime
    ([ADR 0013](decisions/0013-rtx-only-addons-hidden-without-rtx.md)). It holds the folders to hide,
    the ones a search actually left out, and `search_hooks`: empty until `filesystem_stdio.dll` is seen,
    then one entry with its hooked import count for the latest copy seen (loader 0.16.0 listed every copy).
    `package_presentation.hooks` is the same for the presentation's read hooks.
  - `notes` says what did not work as planned: `an earlier session report write failed`,
    `module import hooks were incomplete`, `no file-search imports found to hook`,
    `no filesystem read imports found` (loader 0.16.0 named the module in the last two).
  - One writer thread writes the file, outside the loader lock, each time something changes; start-up
    waits up to a second for the rows it has before it hands control back to the game. A crash while a
    DLL loads can leave that DLL's rows out of the file.
  - A `process_id` other than the running game's means the file is from an earlier launch.
  - The file is never written when any folder below the game root on its path is a link (R1-005).
- `status.json` gains `"session": {"cvars", "cvars_exec", "recorded", "restore_values",
  "restore_exec", "patches", "render_recipes", "render_recipes_allowed", "render_recipe_not_applicable",
  "patches_allowed", "overrides", "hooks", "hidden_addons", "module_dependencies", "notes"}`:
  what start-up set up.
- The journal's package records carry `"requires_remix": true` for packages that set it.
- From loader 0.3.0 they also carry `"module_dependencies"` for packages that declare them
  ([ADR 0024](decisions/0024-bundled-addons-and-module-dependencies.md)): the start-up code reads them
  from the journal in sessions without a runtime too. An older loader cannot read such a journal.
- `native-loader/session_cvars.json`: `{"schema": 2, "restore_issued": bool, "values": {name:
  the user's value}, "session_values": {name: the RTX session's value}}`. Schema 1 (without
  `session_values`) is still read. The record's life
  ([ADR 0010](decisions/0010-rtx-session-extras.md), [ADR 0014](decisions/0014-r1-hardening.md)):
  1. It is written before the first RTX session that changes a variable `config.cfg` archives.
  2. A start without RTX, whose journal could be read, writes `nativeloader_restore.cfg`, adds
     `+exec nativeloader_restore.cfg` and sets `restore_issued`. The cfg holds only the values that
     `config.cfg` still has at the session's value: one the user changed since is left alone. If none
     is left, the record is deleted instead.
  3. The start after that deletes the record.
- The two generated cfgs begin with `// Generated by the GMod native loader`; the loader replaces or
  removes only files that do. Uninstall removes them and `session.json`; it keeps a pending record.


## R6 T1 layer order

The earlier "low-to-high" description of `activation.layers.dxvk` does not apply to Remix's
`rtx.*` options. Their first listed DXVK layer containing a key wins: loader Remix layers precede
the package copies. DXVK's merged `dxvk.*`/`d3d9.*` config instead takes the last value. The root
`dxvk.conf` remains last; `rtx.conf` and `user.conf` keep their stronger Remix priorities.

## R6 T1 performance tiers and GPU crash diagnostics (ADR 0062)

Schema 1 accepts these additional optional keys (older loaders reject them as unknown):

| Key | Default | Rule |
|---|---|---|
| `remix.performance_tier` | `"auto"` | `"high"`, `"medium"`, `"low"` override GPU selection; an invalid value/type uses auto and adds an activation note |
| `remix.memory_profile` | `"auto"` | Loader 0.13.0 (ADR 0101): `"minimum"`, `"recommended"`, `"high"` override the memory profile, with that profile's computer's budgets at most the measured memory; an invalid value/type uses auto and adds an activation note |
| `diagnostics.gpu_crash_dumps` | `"off"` | `"next_start"` once, `"always"` every RTX activation; invalid values/types use off with an activation note |
| `diagnostics.memory_telemetry` | `"on"` | `"off"` stops the memory history (R6 T2, ADR 0063); invalid values/types use on with an activation note |

Auto selects the NVIDIA adapter with the most DXGI DedicatedVideoMemory. The VRAM tier is low
through 8.5 GiB, medium through 12.5 GiB, high above. Recognized consumer RTX model classes 8/9,
7 and 5/6 limit it to high, medium and low respectively; Laptop lowers the class one step, and
Ti/Super do not change it. Use the lighter of class and VRAM. An unmatched description uses VRAM
alone. Known non-NVIDIA adapters keep `non-nvidia.conf` and get no tier layer. A failed/empty query
uses no GPU layer in auto; it honors an explicit tier override and reports "GPU not read".

| Path under the game root | Ownership / behavior |
|---|---|
| `native-loader/packages/<runtime>/<version>_<generation>/config/dxvk-tiers/{medium,low}.conf` | Ordinary runtime payload, journaled and checked before activation; no new manifest field |
| `native-loader/remix/tier.conf` | Regenerated short copy of the selected package tier; a pre-R6 package gets the built-in low fallback, or no layer for medium/high |
| `native-loader/remix/vram.conf` | One generated `rtx.lowMemoryGpu` setting for automatic low on an adapter with known VRAM. Activation rewrites it and places it before the packaged or built-in tier when usable ([ADR 0314](decisions/0314-small-fixes-of-the-next-loader.md)). |
| `native-loader/remix/diagnostics.conf` | Generated only when diagnostics apply; enables Aftermath, resource tracking and startup GPU crash state |
| `native-loader/remix/memory.conf` | Loader 0.13.0 (ADR 0101): regenerated at each RTX start with `d3d9.managedTextureBudgetMiB` and `d3d9.releaseManagedHostCopies` for the memory profile; one that cannot be written is not listed (the runtime then sizes its own budgets, ADR 0100) |
| `native-loader/remix/gpu-crash-dumps.used` | Loader-owned atomic one-start marker; any existing marker, including an empty one, counts as consumed; an RTX start in diagnostic off mode removes it best effort |
| `native-loader/logs/gpu/` | Local dump destination; absolute path in this process's DXVK_AFTERMATH_DUMP_PATH, reported in activation.environment; Remix may upload Aftermath dumps through Sentry with the player's crash-reporting consent |

For one capture set `"diagnostics": {"gpu_crash_dumps":"next_start"}`. After preparing the
layer/folder, the first RTX activation attempt claims the marker before runtime initialization.
Later startup failure/crash does not re-arm it. To ask again, close the game and remove only
`native-loader/remix/gpu-crash-dumps.used`; keep the config at next_start. Alternatively, set the
diagnostic mode to off, start RTX once, then set next_start again: the off-mode RTX start removes
the marker best effort (a failure adds a note and keeps RTX). Always leaves the marker alone and
ignores it. Config is never rewritten. Read-only `nlctl activation` and the menu preview never
consume or reset the request; starts with RTX disabled do not either.
A preparation failure is reported and skips diagnostics. Generated files may remain when unused;
unused files are not listed, and no logs or dumps are deleted by this switch.

The loader creates the dump folder locally. Remix hands Aftermath dumps to its Sentry crash
reporter and uploads them when the player accepts Remix crash reporting. Enabling diagnostics
does not grant that consent; R6 leaves the runtime's reporting behavior unchanged.

The DXVK list is tier, non-NVIDIA (mutually exclusive), package short copies, the memory profile's
`memory.conf` (loader 0.13.0), diagnostics, then the user's nonempty list or root `dxvk.conf`. The RTX list is unchanged. Standard RtxOptions take the
first DXVK layer holding the key; merged DXVK/D3D9 options take the last. Despite its prefix,
`rtx.enableGpuCrashState` is a merged DXVK startup option, so it stays with Aftermath diagnostics.
A player's root DXVK options or DXVK_ENABLE_* environment can override diagnostics. Saved Remix
settings and `rtx.conf` retain their stronger priority over tier defaults. The built-in low layer:

```
rtx.lowMemoryGpu = True
rtx.opacityMicromap.cache.maxBudgetSizeMB = 512
rtx.skyProbeSide = 1024
rtx.volumetrics.froxelGridResolutionScale = 8
rtx.terrainBaker.cascadeMap.levelResolution = 2048
```

`activation.performance_tier` (interface I2) is
`{"tier":"high|medium|low","source":"auto|config|fallback","reason":"one line","adapter":"description","dedicated_vram_mib":0,"layer":"listed path or empty"}`.
Source config identifies every explicit override, including one using built-in low defaults.
Source fallback identifies automatic low selection using the built-in layer. Without NVIDIA the
adapter is empty and the reason explains why; known non-NVIDIA hardware still gets no tier layer.
An unwritable package copy uses its source path as ADR 0036 already does; I2 then names that path.
An unwritable built-in fallback is omitted from the effective list/environment, with an empty I2
layer and a note; RTX still starts and cannot read an older fallback left at that path.
`activation.notes` reports recoverable tier/config/diagnostic issues, also in the bootstrap log.

`activation.memory` (loader 0.13.0, ADR 0101) is `null` when no memory profile was chosen (RTX not
activated), otherwise
`{"profile":"below_minimum|minimum|recommended|high","source":"auto|config","reason":"one line","vram_mib":0,"ram_mib":0,"warm_characters":0,"warm_mib":0,"managed_texture_budget_mib":0,"release_host_copies":true,"layer":"native-loader/remix/memory.conf or empty"}`.
`vram_mib` is the largest hardware adapter's dedicated VRAM, any vendor, and `ram_mib` the total
physical memory; 0 means not read. The hotloader reads `warm_characters` and `warm_mib` (R13-A); an
empty `layer` means the memory layer could not be written.
The menu shows the effective tier and source only with a listed tier layer and an adapter name;
high, pre-R6 medium, failed tier writes and vanilla fallback show no tier row. Read-only preview
also applies the ADR 0056 recipe refusal. Its seven-language translations are
agent-written and await review. No license/trust/path/off-switch or loader version change.

The loader's `status.json` has a sorted `capabilities` array. A reader treats an absent array as empty. `session.render_recipes` is null or a verified `{sequence,key}` receipt. The module watcher's `session.json` also carries that receipt and records `source` on each patch, with `label` for a signed group. A signed pattern missing from the mapped build has result `absent`. [ADR 0311](decisions/0311-render-recipes-from-a-signed-file.md)

### Render recipe reporting after the signing review

| File and field | Meaning |
| --- | --- |
| `status.json capabilities[]` | Sorted capabilities of this start. Missing means empty. `signed-render-recipes`: the build trusts a key for recipes. `accelerator-without-rtx`, `processor-set`: in every build that has them. `account-subscriptions`: only in a start that read and used the account's list ([ADR 0313](decisions/0313-workshop-packages-follow-the-signed-in-account.md)). `self-update`: a key trusted for `loader-update` and System32's `winhttp.dll` on disk ([ADR 0317](decisions/0317-the-loader-updates-itself.md)). |
| `status.json session_token` | Existing PID and creation-time token. The mounted guard and client compare it to their own process before using its recipe settings. |
| `status.json session.render_recipes_allowed` | The player's `patch_sets.allow_rtx_render_patches` setting for this process, including inactive or failed RTX starts. A 0.16.0 report has no field. The guard honors explicit false from its own process. |
| `status.json session.render_recipes` and `session.json render_recipes` | Null for manifest policy. A committed signed selection records integer `sequence` and public signer ID `key`. A rollback may lower the sequence. |
| `status.json session.render_recipe_not_applicable[]` and `session.json render_recipe_not_applicable[]` | One entry per excluded signed set. Each gives `module`, engine `label`, first failed `condition` (its `file` and `contains` or `lacks` text), and `reason`, including unreadable or excessive input. Empty for manifest policy. |
| `status.json session.patches` and `session.patches_allowed` | Count of selected patches after filtering and deduplication, and whether that count is nonzero. These describe eligibility. The watcher records actual observations separately. |
| `status.json session.notes[]` | Includes signing fallback or the successful sequence and signer, and a warning for an unusable enrolled candidate skipped before a valid co-signature. |
| `session.json patches[].module`, `.name`, `.source`, `.label` | Target and recipe name. `source` is `manifest` or `signed-file`. Signed rows include the engine label. Observed pre-commit manifest rows are retained. |
| `session.json patches[].result` and `.reason` | Latest observation for this prepared patch. Values include `applied`, `absent` for an unmatched signed pattern, `skipped` with a reason for ambiguity or a declined write, `unreadable` for an unknown match count, `write-failed`, `cache-flush-failed`, `protection-restore-failed`, `missed-before-activation` and `not-recognised` (a module named like a signed target, mapped under a path the watcher could not match to `bin/win64/<module>` under any spelling it prepared; not patched). |
| `session.json patches[].observations`, `.missed_before_activation` | Number of observations for this bounded result slot, including a missed initial mapping. When present and true the early mapping was missed, even if a later mapping succeeded. |
| `session.json notes[]`, `hidden_addons.search_hooks[]`, `package_presentation.hooks[]` | Diagnostics include an earlier report write failure or incomplete import hooks. Each hook-count array describes the latest observed filesystem module. The worker serializes snapshots for both policies. |

The watcher writes asynchronously. Its single disk writer orders snapshots for manifest and signed selections. Start-up waits up to a second for that writer before it hands control back to the game, so start-up's rows are on disk then; each later change wakes the writer at once. A write failure is logged once as `session.report_error`; a subsequent snapshot includes a note. A crash while a DLL loads, or another abrupt exit, can precede the write of the last rows. [ADR 0311](decisions/0311-render-recipes-from-a-signed-file.md)

Schema-1 config accepts `performance.processor_set` (`"off"` or `"one-cache"`) and `load_accelerator.without_rtx` (Boolean, default `false`). The processor choice and accelerator grant or verification refusal are in `session.notes`. The corresponding capabilities are `processor-set` and `accelerator-without-rtx`. A deliberately RTX-off start that grants the accelerator holds `garrysmod/data/native-loader/accelerator-<pid>-<creation-time>.txt` until exit. The token uses the decimal Windows creation FILETIME. Only that process presents the marker under the virtual search path `native-loader/status.json/<marker>` in DATA. An ordinary marker left on disk grants nothing. [Processor selection](decisions/0316-an-optional-processor-set-for-the-game.md) · [Accelerator grant](decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)

The running-game claim uses session-local kernel objects. It names the game root and, when it can be read, the root folder's identity (volume serial number and file id), so the same install under another spelling is recognised. Each start removes `accelerator-*.txt` markers no live process holds. A deferral for an unidentified game records `deployment.blocked_by` as `running_game` and gives the PID and cause in `deployment.reason`. [Running games](decisions/0315-a-running-game-that-is-known-does-not-block-deployment.md)

## Bootstrap updates

All paths below are relative to `native-loader/updates/`. The update uses the same volume as `bin/win64`. A start without `journal.json` makes one existence check and needs no update directory. The folders below the game root that the update touches (`bin/win64`, this tree) must be ordinary directories; how the game root itself is reached (a junction to a moved library) does not matter.

| Path | Purpose |
| --- | --- |
| `history.json`, `records/<record sha256>/loader-update.json[.sig]` | Highest accepted sequence and its exact signed record, revoked digests, and versions rolled back here (not offered by themselves again; a deliberate choice in the review clears the mark). A committed update also keeps its own signed record here for the repair command. |
| `stage/<record sha256>/` | Verified `winmm.dll`, `wsock32.dll`, exact record and signature, and the prospective schema-1 `bootstrap-install.json`. Removed when the update ends. |
| `helper-<sha256>.dll` | Hash-checked copy of the loader that approved the update. It does every later step (swap, undo, rollback, repair). The journal's `helper` names it; it is kept with a committed update's backup. |
| `backup/<old version>/` | Original DLLs, the `.pdb` files the receipt proves are the loader's, and the receipt as applicable. A missing original stays absent on restoration. An existing, different backup stops installation. Kept after a commit until the next consent. |
| `journal.json` | Schema, phase, consent (version, sequence, pair, UTC time, record digest), old version and pair, symbols, old/new receipt digests, helper digest, trial `attempts` and helper `tries`. Written by flushed same-volume replacement that waits out a brief reader. Present only while an update is in flight. |
| `last-journal.json` | The journal of the last update that ended (`committed`, `rolled_back`, `cancelled`) or was set aside because the files are no longer its own. No start reads it; the next consent and the repair command do. `tools/install-loader.ps1` moves a `journal.json` here when it installs or uninstalls. |
| `game.lock`, `state.lock`, `trial.lock`, `helper.lock` | Game lifetime (the helper holds it exclusively only for the swap or restore itself; a start waits up to two seconds), serialized journal access, one trial judge and one exit helper. Released by Windows on process termination. The swap also requires the existing `native-loader/lock`. |
| `work/`, `update.log`, `last-result.txt` | Temporary files for atomic replacement, bounded local diagnostics, and the helper's most recent outcome for the review window and the repair command. |

Consent publishes `pending` last. The helper verifies it from disk, checks the policy online and backs up the old files, all without the game lock; then, under it, writes `swapping`, places both DLLs and the refreshed receipt and writes `trial`. A rename refused with nothing replaced, or an interrupted swap once undone, returns to `pending` with one more try; six tries, a withdrawal by the project or the player, or a consent that no longer verifies end in `cancelled`. An offline helper leaves it pending until another exit. The enabled new loader counts each trial start before startup, then writes `committed` on handoff. Two unacknowledged attempts, or an explicit repair of an installed update, lead through `restoring` to `rolled_back`. Interrupting restoration resumes from the same backups. A conflicting destination is kept for inspection. A terminal journal is retired at once to `last-journal.json`, and so is any journal whose files a start finds are no longer this update's. [ADR 0317](decisions/0317-the-loader-updates-itself.md)

The delivered update ([ADR 0323](decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)) lives in the RTX package's private payload, under its `loader/` folder: the
record, its signature and the two DLLs as the package deployed them. A start reads only whether the record is there;
the updater reads the files through the journal's size and SHA-256 when it judges the offer and when the player
reviews it. `journal.json` and `last-journal.json` carry `source`, `package` or `github`: where the approved files came
from, which the helper's final check asks again; an absent `source` means `github`, and a reader passes over a
top-level key it does not know. `update.log` keeps its newest outcomes: at 1 MiB it becomes `update.log.1`. `garrysmod/data/native-loader/status.json` has `loader_update`
(`{"version", "source": "package"}` or `null`): the update this start offers, which the menu's reminder shows.
