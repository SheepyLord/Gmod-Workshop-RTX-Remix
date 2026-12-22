# The next loader's features: report

2026-12-02, Claude (the lead), with seven Codex workers until the user's message of 20:28 and Opus subagents after
it. Decisions: [ADR 0320](../decisions/0320-signed-project-files.md) (signed project files),
[ADR 0311](../decisions/0311-render-recipes-from-a-signed-file.md) (render recipes from a signed file),
[ADR 0312](../decisions/0312-faster-unchanged-starts-and-package-updates.md) (faster unchanged starts and package
updates), [ADR 0313](../decisions/0313-workshop-packages-follow-the-signed-in-account.md) (Workshop packages follow
the signed-in account), [ADR 0314](../decisions/0314-small-fixes-of-the-next-loader.md) (six small fixes),
[ADR 0315](../decisions/0315-a-running-game-that-is-known-does-not-block-deployment.md) (a known running game),
[ADR 0316](../decisions/0316-an-optional-processor-set-for-the-game.md) (the processor set),
[ADR 0317](../decisions/0317-the-loader-updates-itself.md) (the loader updates itself),
[ADR 0318](../decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md) (the load accelerator without RTX),
[ADR 0319](../decisions/0319-rtx-water-and-the-debug-module-on-both-engine-lines.md) (RTX Water and the debug module
on both engine lines). The signed project files record was written as 0310 and became 0320 because another session
took 0310 on `main`. Designs: [loader-next-designs.md](loader-next-designs.md).

**Released as loader 1.0.4** by `.github/workflows/build.yml` on the tag `v1.0.4` (see [The release](#the-release)).
The round is `48248fff..dbfbe1a6`, with `main` merged in as `23497e0a` and the packaged modules built from the round's
sources in `dbfbe1a6`, merged to `main` as `8a8b13ad`; the release adds records 0322 and 0323 (0321 is another round's).

## What was asked

The user, 2026-12-02, approving the five designs of [loader-next-designs.md](loader-next-designs.md): "Current x86-64
build in a running game and dev build test passed by human. Old loader (<0.16) should be ignored. Using the most recent
package. With Codex, please built all items recorded in the loader-next-designs.md Please also drop the local built
native loader to my field game for me to test after you finish."

The same evening, about the two modules [ADR 0309](../decisions/0309-the-packages-native-modules-on-both-engine-lines.md)
had left off on the default branch's engine: "Additionally, Not ported: RTX Water's native core and the debug module
stay off on the default/dev engine; Water draws its Lua meshes there. Also delegate CodeX to port it."

At 20:28: "Tell the CodeX subagents to packup and stop. Then, we switch Opus subagents in Claude CLI instead."

Earlier that day, about the release: "You can run github actions to build the new loader but don't make the release
yet, I am planning to ship a few more features in the new loader."

So: every design built, taking the recommended option of each except where an independent review led the lead to
depart (below); compatibility with the released 0.16.0 only ("Old loader (<0.16) should be ignored"); the package is
the current one; nothing released. The built loader has not been put into the field game yet; that comes next, with a
backup of what it replaces made first.

## How it was built

Seven pieces, each alone in a git worktree beside the integration worktree, one Codex worker each until 20:28:

| Letter | What | Records |
|---|---|---|
| S | Signature checking (ECDSA P-256 through Windows CNG), `nlctl keygen`/`sign`/`verify`/`check-keys`/`check-recipes`, render recipes from a signed payload file with "when" conditions, the `capabilities` array in `status.json` | 0320, 0311 |
| P | Faster unchanged starts (folder listings) and package updates (shared payload files), moves and deletes bound to verified handles, durability barriers | 0312 |
| F | Six small fixes: the first-install disk-space window, the early WER switch, the stop location in the crash window, long and relocated package paths, the old multiplayer handler removed, the low-memory GPU default | 0314 |
| W | RTX Water's native module and the debug module for both engine lines (package only) | 0319 |
| U | The loader updates itself | 0317 |
| A | Workshop packages follow the signed-in Steam account | 0313 |
| B | A known running game does not block deployment, an optional processor set, the load accelerator without RTX | 0315, 0316, 0318 |

S, P, F and W were first reviewed by independent Codex reviewers before 20:28, and their first fix rounds were Codex
too. At 20:28 every worker packed up and wrote a hand-over. From then on Opus subagents did the rest: an independent
verification of S's fix round and S's second fix round, P's third round (the first-install cost and the durability
rework, with F's deployer changes merged in), the independent reviews of U, A and B and their fix rounds, the
deployer's account cases and their review, and the integration. The lead (Claude) wrote the briefs, decided every
point where a review and a design disagreed, and runs the game sessions.

Integration on `loader-main-1`: S's two commits fast-forwarded, F and W cherry-picked onto them; then A, S's third
commit, B, P with B's and A's deployer hunks re-applied on P's reworked deployer, U with its capability, the
development key and the signed recipe file, the hidden test desktop and the renumbering of S's record. The account
cases in the deployer come last (below).

## What was built

### Signed project files and render recipes (ADR 0320, ADR 0311)

**For the player:** a future game update that moves the bytes the seven render recipes patch can be followed by a
package update instead of a loader release: the package carries the recipe sets for each engine build in a signed file,
and the loader applies a set only when the project's signature over it verifies and its conditions hold. Without a
valid signature the manifest's seven recipes apply as with 0.16.0, and the log says why.

- **The signature.** ECDSA P-256 over SHA-256 of a purpose-bound input (`gmod-native-loader signed file v1`, the
  purpose `render-recipes` or `loader-update`, the exact bytes), in a detached `<file>.sig` (strict JSON, at most
  8,192 bytes, up to eight co-signatures). Windows CNG does the work; `bcrypt.dll` is bound from System32 at use time,
  so both proxies keep a KERNEL32-only import table. Public keys are compiled in from
  `loader/core/src/project_keys.inc`; a release build keeps only release keys and refuses to compile with none; a
  development build keeps both kinds. The built DLLs carry a `.nltrust` section the bundler compares with the table.
  A candidate key Windows refuses is skipped with a note and the next signature is tried; only a missing provider ends
  the check.
- **The key.** The development key `project-dev-1` (both purposes, development tier) is enrolled; its private half is
  outside the repository, in the maintainer's Windows profile, protected by DPAPI for that account. `nlctl check-keys`
  passes and `nlctl verify` reports "Verified by project-dev-1" for the indexed recipe file.
- **The tools.** `nlctl keygen --id <id> --out <file>` (the private half DPAPI-protected for the current Windows user
  by default, written through a temporary readable by that user only), `nlctl sign --purpose <p> --key <file>|--key-env
  <NAME> <file>` (an OS-owned lock taken first, the input held against writes until the sidecar is renamed into
  place), `nlctl verify --purpose <p> <file>`, `nlctl check-keys`, `nlctl check-recipes`. No diagnostic prints a key
  operand. [`tools/recipe_inputs.py`](../../tools/recipe_inputs.py.md) validates a recipe document and its sidecar
  before `tools/inputs.py import`, the fixes builder and the combiner store them.
- **The recipe file.** `native/payload/recipes/render-recipes.json` and its `.sig` are ordinary payload files in the
  schema-1 manifest's `files` table, which 0.16.0 deploys and ignores; indexed as
  `packages/fixes/recipes/render-recipes.json` with `render-recipes.json.sig`. Schema 1: a `sequence` and up to 64 sets,
  at most 1,024 patches, at most 32 naming one module, 256 KiB. A set may have `when`: up to eight conditions on a file
  below `bin/` (`contains` or `lacks`, 1-64 printable ASCII bytes, the file read once, at most 64 MiB). The first file
  has seven recipes per engine line: the x86-64 line's when `bin/win64/vstdlib.dll` contains `VEngineCvar007`, the
  default, prerelease and dev line's when it contains `VEngineCvar004` and lacks `VEngineCvar007`. The verification
  found exactly one set per module selected on each of four read-only game copies (two x86-64 builds, public, dev) and
  every selected patch once in its DLL, 7 of 7 per copy.
- **Where it is applied.** Only for the active allowlisted distribution owner with a unique package identity and one
  owned runtime DLL record, with the player's switch `patch_sets.allow_rtx_render_patches` on, and both recipe files
  matching their journal records. The files are read through handles opened relative to the game root (which may be a
  junction), refusing a link below it. Everything is prepared before activation commits; the DLL notification only
  writes precompiled patterns into bounded result slots and signals one writer thread outside the loader lock, which
  writes `session.json`; start-up waits up to one second for it before handing control to the game. A target already
  mapped at activation gets `missed-before-activation` and is never patched late. A module named like a target but
  mapped from outside every spelling of the game root (a junction to the game folder) gets `not-recognised` and is not
  patched.
- **The engine guard** reads its own process's `status.json` once and skips its four classic variants only when the
  report says `render_recipes_allowed: false`; a 0.16.0 report (no field), a missing or unreadable report, or one from
  another process keeps the released behaviour. The guard now links `nl_core` (about 54 KB of its 644 KB, no new
  import); `tools/ci/pins.json` lists `loader/core` and `third_party/lzma` among its sources.
- **Reports.** `status.json`: a sorted `capabilities` array (a missing one means empty), `session.render_recipes`
  (null or `{sequence, key}`), `session.render_recipes_allowed`, `session.render_recipe_not_applicable[]`.
  `session.json`: the same receipt and exclusions; `patches[]` is now one row per prepared patch with `observations`,
  `source` (`manifest` or `signed-file`), `label` and the latest `result` (`applied`, `skipped`, `absent`,
  `unreadable`, `write-failed`, `cache-flush-failed`, `protection-restore-failed`, `missed-before-activation`,
  `not-recognised`), where 0.16.0 wrote one row per application. The companion's `nativeloader_status` reads both
  shapes. [On-disk layout](../ON_DISK_LAYOUT.md#render-recipe-reporting-after-the-signing-review)
- **Capability:** `signed-render-recipes`, when the build trusts a key for the purpose (development builds of this
  tree do).
- **With 0.16.0 and an older package.** 0.16.0 deploys the two files and uses the manifest's seven recipes, whose
  reviewed digests are unchanged; its guard behaviour is unchanged. The new loader with a package that has no recipe
  file uses the manifest's seven.

### Faster unchanged starts and package updates (ADR 0312)

**For the player:** a start with nothing to deploy checks the deployed files faster, a package update reuses the
runtime files that did not change instead of unpacking them again, and a full update is several times faster. The
first install is no slower than with 0.16.0.

- **Unchanged start.** One listing per folder instead of a query per file, bounded (1,024 entries a folder, 32,768
  overall, 2,048 folders, 2 MiB of names); anything ambiguous, private files and an incomplete listing are queried
  directly. The journal is parsed once per command under the lock.
- **Package update.** A new generation keeps an exact current or previous private payload folder of the same package,
  or hard-links a private file of the same relative path after checking its size, time and SHA-256 and that every name
  of it is explained by the journal; anything else, and a read-only candidate, is extracted. Root files of the game stay
  independent copies. A failed link falls back to extraction with the existing space check.
- **Safety.** Moves and deletes act on the verified handle (`SetFileInformationByHandle`, no replace); parents are
  pinned. A private file found damaged during an update that could not be repaired keeps that generation from
  activating in this start, with the path in the reason: stricter than 0.16.0, which never looked. Rollback checks that
  every private record belongs to exactly one matching package folder.
- **Durability.** Renames inside a transaction are made durable at barriers (each changed folder flushed once) before
  any step that depends on an earlier unflushed one and before the commit record; on a volume that is not local NTFS
  every rename is write-through, as in 0.16.0. A freshly extracted and verified file is placed without being read again,
  as in 0.16.0.
- **Files and reports.** `state.json` stays schema 1. New private staging data:
  `native-loader/staging/<transaction>/dir-claims/` with an `ids` receipt; a version folder may get a numeric suffix.
  No new config key, capability or report field.
- **With 0.16.0.** The released loader reads and writes these journals and applies its own checks; recovering a
  released intent can leave an empty folder; an older loader recovering a new intent follows its own rules. The gate
  restores a released writer's journal and folders from checked-in text (`loader/cli/tests/fixtures/v0.16.0/`) and
  rolls back across both.

**Measured** (synthetic `nlctl apply` on a replica of 16,000 root files and 210 private files with four DLLs of 512 MiB
in all, on a machine loaded by other agents' builds and tests; single runs per build per sitting, so only the ratio
within a sitting is evidence):

| Scenario | 0.16.0 | Reviewed build | Reworked (merged) |
|---|---:|---:|---:|
| First install, sitting A | 129.1 s | 118.7 s | |
| First install, sitting B | 105.6 s | 93.1 s | 82.3 s |
| Unchanged start, B | 1.77 s | 0.52 s | 0.57 s |
| Updated package, identical private payload, B | 7.74 s | 1.37 s | 1.41 s |
| Updated 224 MiB DLL, B | 10.79 s | 4.59 s | 4.00 s |
| Full update, every root and private file changed (A; reworked alone, later) | 343.6 s | 197.2 s | 87.7 s |

The bulk of every first install, 0.16.0's included, is the per-file flush of 16,210 staged files (72-86 s). An earlier
three-run median of the reviewed build (194.953 s against 110.115 s for a first install) did not recur and is put down
to machine load. Not measured: cold-cache starts, the real package, either start-up route in a game.

### Workshop packages follow the signed-in account (ADR 0313)

**For the player:** on a computer with several Steam accounts, each account gets the RTX package and the Workshop
content it has subscribed to and switched on; Steam's per-account switch no longer turns RTX off for everyone through
GMod's shared list. When the account's list cannot be read, the start behaves exactly as 0.16.0.

- **The reader** (`loader/core/src/account_subscriptions.cpp`, one read per start, both routes and the RTX client
  module): `SteamPath` and `ActiveProcess\ActiveUser` from the current user's Steam key, then
  `userdata/<account>/ugc/4000_subscriptions.vdf`, then the account again. It ignores fields it does not need; an
  unclear entry makes only that item unknown; junctions on the way are followed; a list changing during the read is
  read again after 20, 40 and 80 ms (at most 140 ms, only then).
- **Config:** `workshop.account`, `"auto"` (default), `"required"` or `"off"`. Under `"auto"` an unreadable account
  gives 0.16.0's policy for that start; under `"required"` no Workshop package is activated, installed, updated or
  removed and nothing is withdrawn; `"off"` never reads the account.
- **When the list decides:** enabled items as today; switched off or not listed: withdrawn with a rollback copy;
  removal without a copy only by 0.16.0's own rule. GMod's `addonnomount.txt` still wins.
- **Reports:** `deployment.notes` gets one `Workshop subscriptions:` line (`known`, `not used`, `unknown`, `off`,
  `not checked`) and one `Workshop item <id>:` line per Workshop candidate, without the account number or Steam's
  folder. The main menu's panel shows a localized line only when RTX is off because of the account (seven catalogs).
  `nlctl plan`, `status` and `rollback` apply the same policy.
- **Capability:** `account-subscriptions`, written per start, only when the list was read and used.
- **With 0.16.0 and an older package.** Without the capability (0.16.0, `"off"`, an `"auto"` fallback, a `"required"`
  start that withheld) the companion keeps 0.16.0's workaround: the mirror into GMod's list (ADR 0189) and the cards
  (ADR 0188). An older package's companion with the new loader does not know the capability either and keeps that
  workaround. What that mirror does for a second account was not checked in a game.
- **Open with the user:** whether `"auto"` stays the default (the lead's departure, below).

**The account cases in the deployer** (`c2bf5822`, then its review round `13dad3d2`; for every withdrawal by the
user: the account's switch or list, GMod's Disable, an unsubscribe):

- A withdrawal while another package's source is unavailable (a download in progress, a broken archive) is deployed at
  once: the packages keep-last-good would have kept are carried into the next generation with their records byte for
  byte and no step for their files, and the withdrawn package goes to `previous`. Only when carrying would put a file of
  the plan over a carried package, deploy a package of its id from another source, or give the generation a second
  runtime or ReShade package, is the generation kept and the withdrawal left for the next start, as 0.16.0 does with
  GMod's Disable. A carried run that fails and is undone keeps the tolerance a kept generation had.
- The rollback copy of a package withdrawn and then unsubscribed is pruned from `previous` in a transaction of its own.
  It needs a candidate for the item: one exists for an allowlisted item in every mode, and for a subscribed content item
  only in a start that reads the account's list; in `"off"` and without a readable list a content item's copy stays until
  the next generation change, as in 0.16.0.
- A rollback hold never makes a withdrawal deploy the plan it held away from: only the withdrawn packages are removed,
  every other current package stays as the rollback left it, and the hold stays.
- The running-game check comes first; dry runs change nothing; the carry and wait notes are written once.
  `nl_tests_faults_withdrawals` interrupts, fails and cuts the power at every change of each path.

Its independent review (Opus) found no blocker, two important and four minor findings; all six were fixed in
`13dad3d2`. The two important ones were the first build's release of the hold, which deployed again the very set the
player had rolled away from, and a pruned copy the record promised for content-only items the code did not make; the
lead decided the hold rule above and that the record states what the code does.

### Six small fixes (ADR 0314)

**For the player:**

1. **A failed first install says why.** A localized window says how much the drive needs, has and lacks (with the
   64 MiB reserve), or that the drive is too small for RTX, or that an interrupted RTX update could not be finished,
   and offers **Continue without RTX** (30-second deadline). Windows write errors 112 and 39 show the known figures.
   Suppressed by the global switches, a disabled config or RTX, and the loading window's off switch
   (`NATIVE_LOADER_LOADING_WINDOW`). An ordinary failed update still shows only the companion's card.
2. **WER snapshots off before deployment.** After the config is validated, enabled starts set the crash and hang
   snapshot-disable bits for this process, also with RTX off, before package discovery; `wer.early=<outcome>` in
   `loader.log` and a line in `session.notes`. As merged, the self-update's check and the running-game claim run before
   it; with no update in flight the first is one existence check. The lead decided to keep the switch where the record
   puts it (after config validation, enabled starts only). The first game session found that the switch never applied
   in a real game; fixed in `7574aaea` (see "What went wrong").
3. **"The game stopped at <module>+<offset>"** in the crash window, only when an Application Error event or a dump
   tied to this process (PID, image, creation time, the final two minutes) and to its exit status proves it; the
   observer appends `exit_observer.stopped=` to this start's log.
4. **Long and relocated package paths.** Discovery, the archive reader and `nlctl` use checked long paths and one
   handle for check, size and read; Workshop items under a moved library or Workshop folder (junctions) work as in
   0.16.0; the development-folder reader is bounded (200,000 entries, 64 levels).
5. **The multiplayer card belongs to the companion.** The loader menu's server-browser handler and its seven labels are
   gone; the Lua card has "I understand, continue", "Don't show this again" and "Back". A package from before
   `0.0.0-dev.20261109012903+a4e42ab9` (R23 and earlier) loses the notice with this bootstrap.
6. **Low-memory default by dedicated VRAM.** For the automatic low tier, `rtx.lowMemoryGpu` is `True` at 8 GiB or
   less and `False` above (a 12 GiB RTX 3060 keeps full replacement-texture detail), written as one file,
   `native-loader/remix/vram.conf`, at each activation that needs it.

No new config key, capability or manifest field. With 0.16.0 the package is unchanged.

### A known running game does not block another install (ADR 0315)

**For the player:** a game running from one install no longer stops another install from deploying, also when Windows
will not let the loader read that game's image path (R27). A game of this install started through another spelling of
its folder (a junction, a `subst` drive, a short name) still defers deployment.

Each start publishes a claim (a page-file mapping and a mutex named for its PID and creation time, holding the game
root and its folder identity, volume serial and 128-bit file id). The deployer compares roots by text and then by
identity; anything it cannot compare is judged as without a claim, which defers as 0.16.0 did. No network path is
opened. `deployment.blocked_by` stays `running_game` with the PID and reason in `deployment.reason`. 0.16.0 games and
vanilla games go through the image-path check as before.

### An optional processor set (ADR 0316)

**For the player:** `"performance": {"processor_set": "one-cache"}` asks Windows to prefer, for the game, the cores of
one last-level cache (on one many-core CPU four characters ran 20% faster and gm_csgoagency 4% slower); `"off"`, the
default, leaves scheduling to Windows. `session.notes` says what was asked ("asked Windows to prefer N of M logical
processors (K cores); Windows may not follow it") or why Windows scheduling was kept, including a cache in another
processor group on a Windows before build 20348. Capability: `processor-set`. 0.16.0 refuses a config with the section.

### The load accelerator without RTX (ADR 0318)

**For the player:** with `"remix": {"enabled": false}` and `"load_accelerator": {"without_rtx": true}`, the load
accelerator also speeds up file lookups in starts without RTX. Off by default.

The grant needs an active committed generation of the allowlisted RTX package owning `garrysmod/addons/nlloadaccel` and
both accelerator modules, every file matched to its journal record by size and SHA-256 through an open handle and held
open until exit. The marker `garrysmod/data/native-loader/accelerator-<pid>-<creation-time>.txt` is presented only to the
granting process under the virtual path `native-loader/status.json/<marker>`; each start removes markers nobody holds.
The draft's `-nortx` switch was removed (a new player-facing switch nobody asked for). The four whole-loader off
switches grant nothing. Notes in `session.notes`; capability `accelerator-without-rtx`. 0.16.0 has no such capability
and refuses the config section. Whether GMod's `file.Find` reaches the hooked search in a real game is untested; if it
does not, the grant is never accepted (it fails closed) and the Lua check needs a redesign before release.

### The loader updates itself (ADR 0317)

**For the player:** with a later loader and the RTX package's menu, **Review update** in the update reminder (or
**Check for a loader update** in the diagnostics panel) fetches the project's signed release record from GitHub, shows
the offered version and its two DLLs, and **Install on restart** replaces both after the game exits. The new loader
tests its own start; after two failed starts the previous loader is restored. Starting the game never goes online.
Manual installation stays the documented way and is never blocked. The released 0.16.0 cannot update itself: one manual
installation is needed. (As released, the update comes with the RTX package and **Review update** reads only the
package; GitHub is asked only by **Check for a loader update**: [ADR 0323](../decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)
and [The release](#the-release).)

- **Never costs a start.** Without an update in flight a start makes one existence check
  (`native-loader/updates/journal.json`). Only a swap or restore provably under way (the mixed pair on disk) and a
  trial that failed twice start the game plainly: the lead decided that a twice-failed trial counts as a restore under
  way, so the loader that failed is not run a third time. Every error in the update code is a log line and a normal
  start.
- **The record.** `loader-update.json` and its `.sig` from `releases/latest/download/`, purpose `loader-update`, schema
  1: sequence (signing time), issue and expiry (180 days), a kill switch, the release version, URL, zip and the two DLLs
  with sizes and SHA-256, revoked digests and the known earlier pairs. A missing or expired record is "no update
  information yet". Downloads go through WinHTTP from System32, bound only on a click; redirects are checked.
- **The swap.** A copy of the consenting loader (`updates/helper-<sha256>.dll`) hosted by System32's `rundll32.exe`
  does every later step. It verifies and backs up before taking the game lock, checks the policy online once more, then
  renames both DLLs under the locks; a start waits up to two seconds for that lock. Lock order is game, then deployment,
  on both sides, every wait is bounded, and a start never holds a lock the helper waits for while the helper holds one
  the start waits for. A refused first rename returns to pending; six tries without success cancel the approval. Files
  are replaced only when the installer's receipt or the signed record proves they are this project's; Steam's app
  inventory is not read.
- **Repair.** The player guide's PowerShell command runs the saved helper with `NativeLoaderRepair`, whatever the off
  switches say, and always writes a sentence to `native-loader/updates/last-result.txt`.
- **Release tooling.** [`tools/loader_update_release.py`](../../tools/loader_update_release.py.md) (`make`,
  `make --first`, `renew`, `disable`, `revoke`); the draft release job expects the signing secret in a protected GitHub
  environment and publishes prerelease tags as prereleases without a record.
- **Capability:** `self-update` (a key trusted for `loader-update` and System32's `winhttp.dll` on disk). Development
  builds of this tree name it, because `project-dev-1` has that purpose.
- **Files:** `native-loader/updates/` and the refreshed `native-loader/bootstrap-install.json`
  ([on-disk layout](../ON_DISK_LAYOUT.md#bootstrap-updates)).
- **The race the hand-over left.** A start just after the helper wrote `trial` found the game lock still held (the
  helper was writing its logs) and ran without the loader. The helper now holds the game lock only for the renames
  (31-78 ms in the fixtures) and a start waits up to two seconds. After the fix, 19 of 20 fixture runs on the hidden
  desktop passed and the race case passed 20 of 20; the one failure was a test that accepted only one of two harmless
  outcomes, now both.

### RTX Water and the debug module on both engine lines (ADR 0319)

**For the player** (package only): on the default, prerelease and dev branches RTX Water's native core and the debug
module open as they do on the x86-64 branch, instead of Water falling back to its Lua meshes and the debug module
staying off. On any engine they do not recognise they refuse with `rtxwater: engine line mismatch` or
`rtxdebug: engine line mismatch`, and Water keeps its Lua surfaces.

- Two new files in the fixes part, `garrysmod/lua/bin/gmcl_rtxwaterMain_win64.dll` and `gmcl_rtxdebugMain_win64.dll`
  (ordinary `lua-binary-module`, `replace-owned`), and both X builds rebuilt: Water version 4 and RTXDebug 0.2.2 from one
  source per module, each checking the engine's cvar and material-system interfaces and table layout at open.
- The review's fixes: Water validates a surface before it locks, budgets it and keeps the previous one on refusal; it
  validates the live render queue before every append; `RTXDebug.Engine.World` returns the install path only behind the
  native developer gate, and other strings drop host paths and account names; an old server's fixes autorun still hands
  the X modules over; the debug client finds the game in both layouts.
- Known limits left as follow-ups (ADR 0319): a Water texture name resolving through a junction inside the install, the
  debug file transport's late limits, CRT work under the loader lock, rebuilds that match in size and function tables
  but not byte for byte, an interrupted build without a matching record.
- No loader change, capability or manifest field. The 0.16.0 reader accepted the revised fixes part (865 files) and the
  combined review manifest (2,407 files).

## The lead's departures from the designs

Decided after the independent reviews; each record says so.

1. **`workshop.account` has three values, default `"auto"`.** The design's "unknown turns RTX off" hits healthy installs
   (Steam closed, a list being rewritten, a Steam client change, Proton) with two full deployments, and the user requires
   update resistance. "Not listed" is treated like "disabled", reversibly. Whether `"auto"` stays the default is an open
   question to the user.
2. **Junctions are not refused** below the Steam library or above the game root anywhere: 0.16.0's behaviour, because
   players move libraries and Workshop folders with them.
3. **The low-memory GPU default is one file written at activation**, not two prepared files checked for edits.
4. **The self-update never costs a normal start**; the Steam inventory reader was removed (it made updates impossible on
   healthy machines); the rollback runs the old loader's saved copy; a rolled-back version is not blocked for good. The
   release signing key, a protected GitHub environment for the signing secret and the release notes' wording are the
   user's decisions at release.
5. **A development signing key** `project-dev-1` (both purposes, development tier) is enrolled; development builds trust
   it, and a tagged release build fails at compile time until a release key is enrolled.
6. **Tests on a hidden desktop.** Every test run goes on a Windows desktop that is never shown; it is the gate's default
   ([testing](../TESTING.md#tests-on-a-hidden-desktop)). See "What went wrong" below.

## The reviews

| Piece | Reviewer | Findings | Fixed | Left, and why |
|---|---|---|---|---|
| S | Codex; then an independent verification of the fix round by an Opus subagent | 19 (3 blockers, 11 important, 5 minor), then 8 new (N1-N8) | All 19; N1-N7 in a second round (Opus) | N8, the release key, is the user's decision |
| P | Codex | 16 (4 blockers, 10 important, 2 minor) plus the lead's point on re-hashing fresh files | All 16 and the lead's point; a third round (Opus) reworked durability | Physical power cuts and in-game timings untested |
| F | Codex | 17 (1 blocker, 10 important, 6 minor) | All 17, finding 1 with 0.16.0's junction behaviour kept (lead) | Real symbolic-link cases need a token that can create them (error 1314 here) |
| W | Codex | 18 (2 blockers, 13 important, 3 minor) | 1, 2, 4-10, 15-18; 12 in part | 3, 11, 13, 14 and the rest of 12 recorded as known limits (lead's decision) |
| U | Opus subagent, from reading | 14 (B1, I1-I5, M1-M8) | B1, I1-I5, M1-M7 (Opus) | M8, the release notes' wording, marked DRAFT for the user |
| A | Opus subagent | 13 (I1-I5, M1-M8) | I1-I5 by the lead's decisions, M3, M4, M6, M7 (Opus) | M1, M2 and I4's remainder became the deployer's account cases; M5 (Proton) unverified; M8 needed nothing |
| B | Opus subagent | 9 (I-1 to I-4, M-1 to M-5) | All but I-3 (Opus) | I-3, the grant in a real game, needs a game session |
| Account cases (`c2bf5822`) | Opus subagent | 6 (2 important, 4 minor) | All six, in `13dad3d2` (Opus) | |

## What the tests cover

The tests below run on synthetic hosts and fixtures under `out`; the game sessions follow in their own section.

- **The final tree:** the full gate (`tools\test.ps1 -Config Release`) passed on `dbfbe1a6`: the conventions with no
  problem (the four packaged module records that waited for a refresh were rebuilt from the round's sources in
  `dbfbe1a6`), CTest 63 of 63, Python 29 (`tools/gmapack`), 29 (`tools/steam`) and 2,536 (`tools`, 14 skipped).
- **S:** the signing, key-lifecycle, enrolled-key, unusable-key and release-policy tests, the recipe watcher (no
  allocation in a notification, a stalled writer), page-aware patching, both synthetic start-up routes with signed,
  unsigned, tampered and mixed files, junction roots, 8.3 and long-path spellings, the companion's reading of both
  `session.json` shapes.
- **P:** process kills at 408 points (first install 80, linked upgrade 88, refused-link upgrade 91, rollback 48,
  uninstall 37, whole-folder reuse 64); a power-cut model at 256 cuts (43 with unflushed renames, 366 recoveries), with
  two negative controls; the released 0.16.0 journal as checked-in text; the released CLI in both directions.
- **F:** the relocation matrix against the released tag (six junction positions accepted); dump and event attribution
  with Windows-generated dumps; the observer's fast restart with two processes; the loading-window test made
  deterministic (the 92-case proxy test binary passed 20 runs in a row under compiler load).
- **W:** 82 focused cases on both lines with the linked DLLs, the import and ABI audit of four game copies (read only),
  the 0.16.0 reader over the revised manifests.
- **U:** the record, the consent and the journal in `nl_tests`; the end-to-end fixture on both routes (`mid-swap`,
  `busy`, `interrupted`, `rollback`, `withdraw`, `offline`, `repair`, `manual`, `junction`, `image` among its 21 cases).
- **A:** both start-up routes with all three settings, Steam closed, a list rewritten during the read, values a later
  Steam adds, a junction above the list, the capability present or absent on every launch; the Lua harness (22/22).
- **B:** claims through a real junction and a real `subst` drive beside a real second install, a forged claim and a
  file-backed locator; the processor-set ranking, groups and Windows builds; the grant on both routes with the shipping
  proxies and the real autorun under LuaJIT.

[Testing](../TESTING.md#the-next-loaders-features-adrs-0311-0320-released-in-loader-104) lists the tests by piece.

## What went wrong in the round, and what was learned

- **Tests that pass here and fail where the release is built.** Three rehearsals before the tag found seven test
  failures the gate on the development machine had not shown. The first rehearsal of the tagged build, with release
  trust locally, built a release-tier bundle and an update record signed by `project-release-update-1`, and showed three
  bundler tests failing under release trust. The dry run of `build.yml` on GitHub's runner (run 47054267647, on `main`
  at `8a8b13ad`) failed three other tests that pass on the development machine: the runner is an elevated
  administrator account on Windows Server, with no Steam. The fixes are in the tests, not in the loader: the bundler
  tests run on fixtures of both trust tiers and no longer depend on the tier the checkout was built with; the
  running-game test switches the debug privilege off in its own token first, so it holds on an elevated account that
  has it enabled; the account test compares the sets of menu files before and after a launch instead of their write
  times (the runner's clock advances every 15.6 ms) and also runs as a machine without Steam; the key file's privacy
  check reads the file's owner and access entries through the Windows API, not through a Windows PowerShell child
  that a PowerShell 7 step can leave unable to load `Get-Acl`. `tools\test.ps1 -Config Release -ReleaseTrust` now
  rehearses the tag's gate on the development machine ([Testing](../TESTING.md#the-release-trust-gate)). The seventh
  came from the last rehearsal, on the release commit: a test of the package import, written after the first
  rehearsal, asserted that the checkout's own `nlctl` is never a release build, which a tag's build is. An eighth
  showed on the runner as a failure in one run of five (run 47083382757): a deployment test rewrote a file with the
  same size right after deploying and expected the rule without hashes to see the change, which that rule, like
  loader 0.16.0's, sees only by the file's time; the runner's clock advances every 15.6 ms, so the rewrite sometimes
  kept the deployment's time. The test now gives the edit a time of its own. The lesson: rehearse the tagged build,
  and push a tag only after the workflow, started by hand on `main`, is green.

- **A workflow line that only a tag runs.** With all of that green on the tagged commit, the first `v1.0.4` tag's
  build (run 47078047216) passed its whole gate on GitHub with release trust and then stopped at the bundle. The step
  said `$flags = if (...) { @('--require-release') } else { @() }` and splatted `@flags`: PowerShell hands a
  one-element array out of an `if` as a plain string, and a splatted string is passed character by character, so the
  bundler got `- - r e q u i r e ...` and refused. A manual run takes the line's other branch, where the value is
  empty, and the local rehearsal called the bundler directly instead of through that line. No release was made from
  that tag. [test_build_workflow.py](../../tools/tests/test_build_workflow.py.md) now runs every script line of the
  workflow that only a tag reaches (the bundle, the signing step's choice between a first record and the published
  one, the release itself) as it is written in the file, with stand-ins for `python` and `gh`, and fails on the
  workflow as it was tagged. The lesson: a rehearsal that does not run the very lines of the workflow has not
  rehearsed them.

- **A defect only a game showed.** The early switch of Windows Error Reporting's snapshots (ADR 0314) passed every
  synthetic test and never applied in a real game. The switch read the process's flags before adding its two bits and
  skipped the write when they could not be read; a process that never set a flag has no flag word, and Windows answers
  "not found" (`0x80070490`) for it, which is every game before the loader runs. The round's first game session showed
  "WER snapshots unchanged: process flags unreadable" in both of its starts. The synthetic host seeds a flag, so the
  tests could not see it. `7574aaea` counts "not found" as an empty word, and the host tests now run without the seed,
  as a game does; the sessions after it show "WER crash and hang snapshots switched off". This is the round's example of
  why a feature is not done before a game session has run it.

- **Test windows on the user's screen.** In the evening, test hosts run directly by agents opened windows on the user's
  desktop and took the keyboard focus while the user was working. The lead's stop-gap launcher then made it worse for
  about 35 minutes: it gave each command a console of its own, and Windows handed that console to Windows Terminal,
  which opens a visible window (measured). The launcher now starts commands with `CREATE_NO_WINDOW`, and every test runs
  on a desktop that is never shown, by default (`tools/lib/hidden_desktop.py`). One known limit:
  `loader/proxy/tests/test_loading.cpp:194` (`GetForegroundWindow() != window`) always passes on a hidden desktop, since
  no window is in front there. The game sessions ran on the hidden desktop too: the session driver was started through
  the launcher, the game inherited the desktop, path traced and took real screenshots. A rule for AGENTS.md (tests run only through the gate, `ctest` or the launcher) is
  proposed to the user and not added.
- **Load the agents made themselves.** One fix round started 28 artificial busy processes to stress a race; the lead
  ended them and forbade it, and those runs were disregarded. Timing tests that fail once under the machine's load are
  rerun alone before they are debugged; the deployer's timings are single runs and are compared only within a sitting.
- **The count of stale records.** Every brief expected two packaged module records to be stale until the lead's last
  step. S's engine-guard change made the guard's two records stale as well, and one Python coverage test failed on it,
  until `tools/ci/pins.json` listed `loader/core` and `third_party/lzma` among the guard's sources. Four stale records
  are now expected, and the count is stated wherever a gate result is quoted.
- **Stray files in the starting folder.** An agent working on U created an empty `loader/core/src/update_disk.cpp` in
  the integration worktree by a relative path in PowerShell, which made the convention check fail there; it was gone
  before the next integration step. Agents of the round start in the integration worktree and must write only in their
  own: a relative path in a shell that starts elsewhere lands in the wrong tree.
- **Records that described a design the review had changed.** Several records kept sentences from before their review
  round (the capabilities "reserved", a fixture that was dropped, "the later implementation wave", the user named for
  a decision the lead made). They were corrected with this report, after a read of each record against the merged
  code.

## The game sessions

The lead's scripted sessions of 2026-12-02 (`tools/poc_session.py` with a probe script that reads the loader's report
and the package's modules from the game's Lua), each with the package's add-ons, a settle of 25 s, a screenshot and a
normal quit. Unless named otherwise they used the final build: the loader bundle `gmod-native-loader-0.16.0+dbfbe1a6.zip`
and the package `gmod-rtx-remix-0.0.0-dev.20261203055910_4241485d.gma`, both built from `dbfbe1a6`. Every session ran on
the hidden desktop: the session driver was started through the launcher and the game inherited the desktop; the first
start with the final package path traced and its screenshots hold a real picture. Logs: `out\next\sessions\` in the
integration worktree (`trial.log`, `hidden.log`, `batch.log`).

**An earlier build on the PoC** (`trial.log`, the package `0.0.0-dev.20261203054350+ad7d3db8`), x86-64 route
(`winmm.dll`, entry point), gm_construct:

- First start: deployed 5,524 changes in 42.7 s (start-up 43.3 s), RTX active. Render recipes 7 of 7 applied from the
  signed file (sequence 1, key `project-dev-1`). Capabilities `accelerator-without-rtx`, `account-subscriptions`,
  `processor-set`, `self-update`, `signed-render-recipes`; the account's list was read ("Workshop subscriptions: known").
  One deployment note: a folder listing refused with Windows error 111 for a long backup path, answered by direct
  queries. The note "WER snapshots unchanged: process flags unreadable" is the defect described above.
- Unchanged start: 0 changes in 0.16 s (start-up 0.34 s), the same recipes; no Workshop source, so no account read and
  no `account-subscriptions`.
- Both: RTX Water's native core running, the debug module loaded, the three modules of the other engine line
  (`RTXFixesBinaryMain`, `rtxwaterMain`, `rtxdebugMain`) refusing with "engine line mismatch"; the engine guard's four
  classic variants `absent` on this engine; 0 Lua errors; normal quits.

**The PoC, the final build** (`hidden.log`, `batch.log`), x86-64 route, the PoC being the x86-64 branch's build of
2026-11-12:

- First start with the final package (`hA`): 141 changes in 3.9 s (start-up 4.7 s), RTX active, recipes 7 of 7 from the
  signed file, capabilities `accelerator-without-rtx`, `processor-set`, `self-update`, `signed-render-recipes`, and the
  note "WER crash and hang snapshots switched off". Water native, the debug module loaded, the other line's three
  modules refusing, 0 Lua errors, a normal quit.
- A map change from gm_construct to gm_flatgrass and a `disconnect` before the quit (`hB`): unchanged start (0.14 s),
  both maps loaded (6.3-9.0 s), 0 Lua errors, a normal quit. The probe ran on gm_flatgrass, where Water was not running.
- Queued rendering set explicitly (`mat_queue_mode 2`, `gmod_mcore_test 1`, `hC`): unchanged start, the same recipes and
  modules, 0 Lua errors, a normal quit.
- Another unchanged start (`hU`): 0.16 s, the same.
- **The released loader 0.16.0 alone** (its `winmm.dll`) with the new package (`hA0`): unchanged start, RTX active, the
  manifest's 7 recipes applied ("manifest (0.16.0)"), no capabilities and no WER line (0.16.0 has neither), Water
  native, the debug module loaded, the other line's modules refusing, 0 Lua errors, a normal quit.

**A vanilla copy of the x86-64 branch's build of 2026-12-02** (`batch.log`):

- First start (`xA`): 2,143 changes in 19.3 s (start-up 19.7 s), RTX active, recipes 7 of 7 from the signed file,
  capabilities as above, the WER switch on, Water native, the debug module loaded, the other line's modules refusing,
  0 Lua errors, a normal quit. A console line about a missing sound file of another add-on.
- The released 0.16.0 alone (`xA0`): unchanged start, RTX active, the manifest's 7 recipes, no capabilities, 0 Lua
  errors, a normal quit; no crash dump in the evidence.
- The uninstall afterwards stopped at first: the installer refused to remove `bin\win64\winmm.dll` as "a changed or
  untracked file" with no matching record (the released DLL the session had put over an installed pair whose receipt
  records another build). That is the installer as designed, and its message says what to do: with the receipt moved
  aside, an install with `-ReplaceUntracked` kept the released file in `native-loader\replaced`, the uninstall removed
  2,963 file-system changes, and the copy checked against its two depot manifests: 2,878 files, 7,282,895,736 bytes, none
  missing, none of another size or hash (one user config file differs, as after any start of the game). The session
  script moves the receipt aside itself from now on.

**A copy of the public (default) branch's build** (`mA`): the launcher route (`wsock32.dll`, `LauncherMain`), 2,142
changes in 28.6 s (start-up 29.6 s), RTX active, recipes 7 of 7 from the signed file (sequence 1, `project-dev-1`),
capabilities as above, the WER switch on. The engine guard's four variants reported `already`: the loader's signed sets
had applied them before the guard opened, so the guard stood down as designed. Water's native core ran (its `Main`
build), the debug module loaded, and the x86-64 builds (`RTXFixesBinary`, `rtxwater`, `rtxdebug`) refused with "engine
line mismatch". One Lua error, `lua/derma/derma_gwen.lua:14: attempt to index local 'tex' (a nil value)`, from the
game's own Derma skin; a normal quit.

**A copy of the dev branch's build** (`dA`): the launcher route, 2,142 changes in 19.6 s (start-up 20.0 s), RTX active,
recipes 7 of 7 from the signed file, capabilities as above, the WER switch on, the guard's four variants `already`, Water
native, the debug module loaded, the x86-64 builds refusing; the probe's NPC was not there (`npcs=0`, six props); 0 Lua
errors, a normal quit, no crash dump in the evidence; the uninstall afterwards ended with exit 0.

**The load accelerator without RTX, on the PoC** (`batch.log`, then `grant2.log`; the real-game check the review of
that piece asked for): the configuration held `remix.enabled` false and `load_accelerator.without_rtx` true, and one
map was loaded with the package's add-ons. All three signs of an accepted grant were there in both runs: the note
"accelerator without RTX: verified nlloadaccel and both modules for this process" in `status.json`, the marker
`garrysmod\data\native-loader\accelerator-<pid>-<start time>.txt` while the game ran, and the console line "load
accelerator (client): 115,288 file lookups answered from memory in 27 folders (6 links)" (113,368 in the first run);
activation was "inactive: remix.enabled is false", the menu said "RTX client payload is disabled", 0 Lua errors. The
first run was counted as failed by the session tool, and ended by it, for one reason: its screenshot. A game that
does not render through the Remix runtime gives `PrintWindow` no picture on a hidden desktop, and there is no screen
to grab instead. The second run, without the screenshot step, ended with a normal quit and exit 0.

## Not tested

- RTX Water's native surface on a map where it has tiles to draw (the sessions' gm_construct reported 0 tiles drawn),
  and a multiplayer server with the previous package.
- A screenshot of a game without RTX on the hidden desktop (the session tool cannot take one there: run such a
  session with `--screenshots 0`, or on the visible desktop when the picture matters).
- The self-update against a real GitHub release record (it needs a release key and a published record), TLS, proxies,
  and the repair command by a player.
- Real Steam accounts: two accounts on one install, Steam closed, a first sign-in, Proton or Wine.
- In-game and cold-cache timings of the deployer; a physical power cut; storage that acknowledges a flush it did not
  perform.
- The first-install disk window and the crash window's stop line in a real game; real symbolic links (the test token
  could not create them).
- The processor set on a machine with several last-level caches, in a game.
- The field game: the user's request, after the sessions.

## What the release took

The steps that were left when the round ended, and where each stands:

1. **The release keys.** `project-release-recipes-1` (render recipes) and `project-release-update-1` (update records)
   are enrolled in `loader/core/src/project_keys.inc`; their private halves are outside the repository.
2. **The protected GitHub environment** `loader-release` holds `NL_LOADER_UPDATE_KEY`, the private half of
   `project-release-update-1`; only `v*` tags reach it.
3. **The release notes**: [docs/releases/v1.0.4.md](../releases/v1.0.4.md); `build.yml` titles the release after the tag,
   takes its body from that file and stops before the build when a tag has no notes
   ([docs/releases/README.md](../releases/README.md)).
4. **The first self-updating release**: `build.yml` makes its record with `tools/loader_update_release.py make --first`
   when none is published; it must be renewed at least every 150 days.
5. **The recipe file**: co-signed by `project-release-recipes-1`, re-imported and indexed.
6. **The packaged modules** that link the core (the RTX client module, VR, the engine guard's two builds) were rebuilt
   from the round's sources in `dbfbe1a6`; a later change to their sources needs `tools/ci/repo_builds.py refresh`
   again.
7. **The version** 1.0.4 in CMake, and the `CHANGELOG.md` subsection "Loader 1.0.4"; the release record
   `companion/nativeloader/resource/loader-release.json` follows the release (the package's next step, above).
8. **Player texts**: `dist/README-native-loader.txt` and the front README describe both files, both branches and the
   updates through the package; the reminder's text in loader 0.16.0 is fixed in that binary, so the release page and
   the notice say that the default branch needs both files.
9. **GitHub's package workflow** (`package.yml`), started by a person, belongs to the package's next step.
10. **The user's answers:** `workshop.account` stays "auto" by default (the lead's choice, open to the user); the
    proposed rule for running tests is unanswered.
11. **Follow-ups the reports name:** W's five known limits (ADR 0319); a network install's readable image keeps
    0.16.0's clearing verdict (B; the lead may decide otherwise); `nlctl_test` links `journal_scope.cpp` (the
    integrator's choice); the processor set has no menu setting; Steam's behaviour at a first sign-in.

## Evidence

- Each worktree's `out\next\<letter>\` (git-ignored): `BRIEF.txt`, `NOTES.md`, `HANDOVER.md`, `REVIEW.md`,
  `FOLLOWUP.txt`, and `VERIFY.md` and `FIX2-REPORT.md` (S), `PERF-REPORT.md` (P), `FIX-REPORT.md` (U, A, B), with their
  logs; the account cases' `out\next\D\REVIEW.md`.
- The integration: `out\next\INTEGRATION-1.md` and `out\next\INTEGRATION-2.md` (the start-up order as merged and the
  lock analysis in its "Piece 5") with `out\next\int1\` and `out\next\int2\` in the integration worktree.
- The final full gate: `out\next\gate-final.log`; the game sessions: `out\next\sessions\` (`trial.log`, `hidden.log`,
  `batch.log`), both in the integration worktree.
- The final artifacts, built from `dbfbe1a6`: the loader bundle `gmod-native-loader-0.16.0+dbfbe1a6.zip` (2,104,355
  bytes) and the package `gmod-rtx-remix-0.0.0-dev.20261203055910_4241485d.gma` (2,410 files, 3,504,076,279 bytes,
  digest `38517173ef5387b1`).

## The release

The user decided on a release on the evening of 2026-12-02 ("Let's continue for a release.") and agreed to its two
public steps in the lead's session ("Yes, go ahead"). Loader 1.0.4 is built and published by `build.yml` on the tag
`v1.0.4`: the release's title is "Remix loader v1.0.4" and its body is
[docs/releases/v1.0.4.md](../releases/v1.0.4.md), followed by the run's own link. It holds everything in this report
and two pieces finished for it:

- **Loader updates delivered by the RTX package**
  ([ADR 0323](../decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)). The user: "Good I asked you
  before I publish, since workshop delivery is what I was expecting, not fetching GitHub." The package carries the
  latest release's signed update record and its two loader files as payload. The installed loader checks them exactly
  as it checks an online record. **Review update** reads only the package and shows only for a delivered update; it
  asks in the consent window and swaps after the game closes, with the trial and the rollback of ADR 0317. **Check for
  a loader update** is the one action that asks GitHub. A start whose package holds the record of the running version
  costs one cheap read and logs nothing. The package build and the import take only a record signed by a release key,
  and the package's record must be renewed within 180 days.
- **A notice for players on the x86-64 beta**
  ([ADR 0322](../decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)). A box below the game's own warning
  gives the three steps to move and a button to the project's latest release on GitHub; a Baidu mirror button shows
  only once the script holds its link, and it holds none yet. Before the release the box was seen in a real main menu of
  the x86-64 build of 2026-12-03, on the hidden desktop with the preview command and the record unchanged: at
  1920x1080 in English and in Russian, and at 3840x2160, it sits directly below the game's warning, as wide as it,
  and fits; no Lua errors; its main button opens the project's latest release page.

Two release keys are enrolled: `project-release-recipes-1` for render recipes and `project-release-update-1` for update
records; the render recipes file is co-signed. The second key's private half is also the secret of the GitHub
environment `loader-release`, which only `v*` tags reach. `workshop.account` stays "auto" by default: the lead's
choice, open to the user. A proposed rule for AGENTS.md (tests run only through the gate, `ctest` or the launcher) is
still unanswered and not added.

**The release, and what the package carries of it.** Loader 1.0.4 was released on 2026-12-03 by run 47088560433 on
the tag `v1.0.4` (`02cc4602`): the bundle, its symbols, the two DLL assets, the update record (the first one, valid
until 2027-06-01) and its signature by `project-release-update-1`. The first tag, on `0f4e2c4f`, could not be
released (the bundle step, above); it was deleted and pushed again on the fixed commit with the user's word ("Yes,
move the tag").

Minutes after the release **Windows Defender's cloud reported the released `wsock32.dll` as
`Trojan:Win32/Tecabans.ST!cl`** and removed it: from the release's zip in a Downloads folder (04:09), from a game's
`bin\win64` (04:11), and from wherever a loader had put the package's copy. `winmm.dll`, built from the same code, is
not reported, and the same `wsock32.dll` had loaded in a game at 04:06, before the verdict. The package with the
release's four files (imported with `tools/loader_update_release.py import`, published at 04:12) was therefore taken
back two and a half minutes later (`fb2aa5d3`): on the test copy loader 0.16.0 could not deploy it (Defender took the
file out of the loader's staging folder) and RTX did not start. Sessions with the released files before the verdict
had passed on the x86-64 build (0.16.0 with the reminder and the notice, 1.0.4 with the recipes verified by
`project-release-recipes-1`) and on the default branch (1.0.4 through `wsock32.dll`).

By the user's word ("While you can keep the dll out, please still ask user to upgrade to 1.0.4") the package's record
`companion/nativeloader/resource/loader-release.json` names 1.0.4, so loader 0.16.0's reminder and the notice for the
x86-64 beta point at the release, and `packages/fixes/loader/` stays empty: no loader file is delivered until
Defender's report is gone. Open: a false-positive report to Microsoft, and a `wsock32.dll` that Defender does not
take for a trojan (a file that only forwards and starts the loader from `winmm.dll`, or code signing).
The changelog's entry for loader 1.0.4 was held back while pushes still changed the package, and went in with the
release commit, whose push left the package as it was: the Workshop's change note announces the loader with the
package that carries it, when players can download it.

Loader 0.16.0 cannot update itself: its players install 1.0.4 by hand once. It keeps working on the x86-64 beta with
the current package.

## Loader 1.0.5: a wsock32.dll without the loader (2026-12-03)

The user's answer after 1.0.4's Defender detection: they reported the file to Microsoft themselves, and "A 1.0.5 with a
small forwarding wsock32.dll that holds none of the loader's code and starts the loader from winmm.dll. This sound
good, go ahead." With it: "You are allowed to test candidates against Defender here. Do the releases and AV trial
before you mark 1.0.5 the latest release, do the usual update workflow after. Note current 1.0.4 user does not need to
update to 1.0.5" and "In the future, we should make the loader pass local AV test."
([ADR 0324](../decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md))

**What changed.** `bin\win64\wsock32.dll` is built from `loader/proxy/forwarder.cpp` alone (126 KB, KERNEL32 imports
only, the loader's version resource as `nl_wsock32.dll`): it resolves Winsock's 75 exports from System32's file, reads
the export table of the `winmm.dll` beside it from an image-resource mapping, loads it by its full path when it offers
`NativeLoaderLauncherRoute`, and calls that export with a small versioned struct (`handover.h`). `winmm.dll` takes the
launcher route with the decisions the route had in its own file (`bootstrap.cpp`: `take`, `launcher_route`); a route
that is not for the process leaves the other's state alone. The loader is one file: the updater's helper, the observer
and the diagnostics are `winmm.dll`'s. `loader.log` keeps `proxy=wsock32.dll` on that route, its system lines are
`winmm.dll`'s, and the forwarder's own lines follow. `tools/package_loader.py` takes the signing table from
`winmm.dll` and requires the forwarder to carry none. The workflow publishes a full release without marking it latest.

**Tests.** Main-layout games get both files; the forwarder exports none of the loader's functions and stays small; a
`winmm.dll` without the route (another program's, a loader up to 1.0.4, none) starts nothing on the main layout while
Winsock still works; the fallback host checks that `winmm.dll` stays pinned when the forwarder is freed; the update
probe and the observer test reach `winmm.dll` by its full path (by its bare name the main layout's process answers
with System32's, loaded first). The gate: CTest 63/63, Python 2,598 + 29 + 29. The leftovers test that failed the
first tag build on GitHub's runner (`test_leftovers.cpp(187)`: a just-ended stand-in still in the process list) waits
up to five seconds for "no other game" now; the tag's build was run again without moving the tag.

**Sessions before the tag** (the locally built pair, marked as a browser download, the published package): the
default branch's copy started through the forwarder (`phase=launcher_main`, `proxy=wsock32.dll`, `winmm.dll` 181 of
181 exports, the forwarder 75 of 75), deployed, applied 7 of 7 render recipes, ran RTX Water's native module, quit
normally with no Lua error; the x86-64 copy started once at the entry point (`proxy=winmm.dll`). Both copies verified
vanilla after the uninstall.

**The release.** `9b681893` passed the workflow by hand (run 47109503043); the tag `v1.0.5` on it built and released
in run 47112045798 (its second attempt; the first stopped at the flaky test above), not marked latest. Assets:
the bundle `gmod-native-loader-1.0.5+9b681893.zip` (1,139,581 bytes), its symbols (7,252,290), `gmod-native-loader-1.0.5-winmm.dll` (2,702,336 bytes, SHA-256 `34a74cf3...`), `gmod-native-loader-1.0.5-wsock32.dll` (125,952 bytes, SHA-256 `fb5a547e...`), the update record continued from 1.0.4's (917 bytes) and its signature by `project-release-update-1`.

**The antivirus trial.** The six published files, downloaded with `gh release download` into a new folder, were copied to a folder on a scanned drive with the mark a browser leaves (`Zone.Identifier`, Internet zone, the assets' own addresses), read, and scanned after ten minutes with `tools/av_check.py`: every file clean, no detection. The released pair, marked the same way, then ran in both test games: on the x86-64 copy after loader 0.16.0 (entry route, one start), on the default branch's copy through the forwarder (`phase=launcher_main`, `proxy=wsock32.dll`, the forwarder 75 of 75, the render recipes verified by `project-release-recipes-1`), each with a normal quit and no Lua error, both copies vanilla again after the uninstall. Defender recorded nothing new on this computer from 06:00 on (its last entries are 1.0.4's, 04:09-04:23). Only then was the release marked latest (`gh release edit v1.0.5 --latest`). The candidate built here had passed the same check before the tag.

**The package.** After the release was marked latest, its four files went into `packages/fixes/loader/` with `tools/loader_update_release.py import` (the record verified by a release-tier `nlctl`), and the package's record `loader-release.json` names 1.0.5. With that package, built here: loader 0.16.0 on the x86-64 copy deployed it, the 1.0.5 files in the payload included, and started RTX (1.0.4's `wsock32.dll` in that payload had made 0.16.0's activation fail); the released 1.0.5 started on both copies and offered no update (the record names the running version); loader 1.0.4's `winmm.dll` with a `wsock32.dll` in place ran, and the menu script's status said `reminder not needed: 1.0.4 is not reminded of 1.0.5`. Normal quits, no Lua error, both copies vanilla after the uninstalls. In these copies Garry's Mod's `BRANCH` reads `unknown`, so the notice for the x86-64 beta itself is covered by its harness (18 scenarios). The gate: CTest 63/63 and the Python suites; one ReShade packaging test failed once while the trials ran (a rebuild with `--force`) and passed alone and in the rerun.

**Loader 1.0.4's players.** The package's menu script sets loader 1.0.4's own "Don't remind me about 1.0.5" for a 1.0.4
whose `wsock32.dll` is in place (its reminder, compiled into 1.0.4, shows whenever the record names a newer release);
a 1.0.4 without it is reminded on the x86-64 beta, where it still runs, and the notice shows it the download step.
Not tested in a game: a loader 1.0.4 installing 1.0.5 through its own updater (ADR 0317's path, tested with this
release's code on both sides in `loader_update.py`, not with 1.0.4's binary).

**What went wrong.** The push of `9b681893` uploaded the package (the RTX client module embeds the loader's version and
was rebuilt), so that upload's Workshop change note names the commit "Loader 1.0.5: ..." about an hour before the
release existed; it carries no download instruction. The changelog's entry waited for the package commit.
