# The next loader release: designs for the user's decision

| Design | What the player would gain | Size | What the user decides |
|---|---|---|---|
| The loader updates itself | Replace both DLLs from the reminder | Large | Source, verification and consent |
| Faster starts and updates | Shorter deployment checks and less unpacking | Medium | Folder listings and shared rollback files |
| Subscriptions per Steam account | Use this account's enabled items | Medium | Account requirement and offline behavior |
| Small fixes bundle | Clearer failures and optional performance settings | Medium | Fixes and defaults to include |
| Render recipes that survive a game update | RTX keeps working after a game update without a new loader | Small to medium | Signed recipe sets, or digests as today |

**Approved by the user on 2026-12-02 and built the same day, unreleased: see [loader-next-report.md](loader-next-report.md). The recommended options were taken except where that report's "departures" section says otherwise. The text below is the proposal as it stood.**

**2026-12-02. These are proposals: none is approved, none is built.** The user approved work towards the next loader release, asked that it not be released yet ("I am planning to ship a few more features in the new loader"), picked the first four subjects from a list of open decisions, and required that the loader still work after a game update. Drafted by a Codex worker from the repository's record, edited by Claude; the fifth came out of the main-branch work itself. The released loader is 0.16.0.

All five designs would use ADR 0308's common startup. On x86-64, `bin/win64/winmm.dll` starts at the executable's entry point. On default, `bin/win64/wsock32.dll` starts at `LauncherMain`. One proxy claims the process. If an update removes both imports, neither runs or logs. The three off switches take precedence. The shared package would keep schema 1, its current loader minimum and the reviewed recipes. Each package test would include 0.14.0, 0.15.0 and 0.16.0. Their strict manifest parser rejects unknown keys. Their secure-session exception requires the exact ADR 0052 render-recipe digests. [Architecture](../ARCHITECTURE.md) · [ADR 0308](../decisions/0308-the-loader-on-the-main-branches.md) · [Proxy](../../loader/proxy/README.md) · [Manifest reader](../../loader/core/src/manifest.cpp) · [ADR 0052](../decisions/0052-scoped-rtx-multiplayer-bootstrap.md) · [Recipe check](../../loader/client/catalog.cpp)

## 1. The loader updates itself

**Problem** The roadmap leaves self-update open. Players replace the GitHub bootstrap by hand under ADR 0017. ADR 0015 corrected ADR 0012's claim that native packages cannot use the Workshop. Package distribution and permission to replace the bootstrap are separate decisions. [Roadmap](../ROADMAP.md) · [ADR 0003](../decisions/0003-native-trust-allowlist.md) · [0012](../decisions/0012-distribution-route.md) · [0015](../decisions/0015-workshop-route-for-native-packages.md) · [0017](../decisions/0017-release-bundle-and-ci.md)

**Proposal** **Review update** would fetch a signed record from a fixed project GitHub location. A public key pinned in the installed loader would verify the project's signature over the release version, asset, sizes and SHA-256s of the zip and both DLLs. A native **Install on restart** prompt would record consent once for those digests, with version and time under `native-loader/updates`. Manual replacement would remain the default.

A verified copy of the current proxy would provide the updater in a same-volume pending folder, hosted by System32's `rundll32` outside the game. Once games and exit observers release both DLLs, it would take the deployment lock, check staged and installed hashes, back up both DLLs and `bootstrap-install.json`, and journal intent. Each rename would replace one DLL. A racing start would only forward until both match. If launch fails or the trial process exits without acknowledging bootstrap handoff for that pair, the helper would restore both backups and the receipt and suppress that version. After power loss, the next functioning proxy would invoke that helper for recovery. Its documented repair command would also work if neither new DLL starts. [Installer receipt](../../tools/install-loader.ps1) · [Observer, ADR 0083](../decisions/0083-external-exit-observer-from-the-proxy.md)

**What stays as it is** The Workshop advertises published releases through ADR 0115's exact `version` and `url` record, checked against the allowlisted runtime owner's journal. [ADR 0115](../decisions/0115-released-loader-record-and-reminders.md) · [Record](../../companion/nativeloader/resource/loader-release.json) · [Native reader](../../loader/proxy/loader_release.cpp) · [Lua reminder](../../companion/nativeloader/lua/autorun/client/nativeloader.lua)

**Alternatives considered** An item supplying both binary and hash could replace both. Pinning future hashes in old loaders needs each build in advance. Compared with hand replacement, the player would newly trust the updater and release signer to install code before the engine starts. A stolen signing key could authorize a replacement.

**Risks and containment** The separate signed record would carry a kill switch, revoked digests, expiry and increasing sequence. Before swapping, the helper would reject a sequence older than the last accepted one, cancel disabled or revoked updates, and defer offline. A hand-installed pair without a receipt must match signed known-release hashes. Commit would refresh the receipt and preserve originals, symbol records and the player's config.

**For the user to decide** Signed GitHub releases with per-file hashes (recommended), or signed Workshop files? Consent for each release (recommended), or standing consent?

**Compatibility** 0.16.0 and earlier need one manual upgrade. On x86-64 the 0.15.0–0.16.0 menu still says one DLL. At release, its linked guide and the editable pre-0.15 first-map reminder would say to close GMod, install both DLLs and keep the config. On default, old loaders may never run, so the release and Workshop pages would carry the same instructions.

**Update resistance** Steam Verify retains authority over depot files. The helper would check current depot ownership and stop on an unknown or claimed path, changed or missing installed bytes, or Windows sharing refusal. Recovery would preserve a player's edits.  
**Tests** Unit tests would cover signatures, consent, revocation and receipts. Synthetic games would race or interrupt each rename. PoC trials on both routes would check upgrade, failed-start rollback, off switches and depot hashes.  
**Size** Large. Proxy, updater, UI, installer, release tooling and tests.

## 2. Faster starts and updates

**Problem** In the field, checking 16,446 unchanged files took 2.2–2.6 s. Updates took 12.1–18.6 s. Round 2 chose package work. Round 3 records that the user declined the loader changes for that round. Proposed ADR 0244 exists only on `loader-speedup`, whose report still says “awaiting approval.” Its two rounds timed `nlctl apply` on a replica with the real RTX payload. The branch's estimate of 0.5 s warm in the field is an inference. [Round 2](load-speedup-2-report.md) · [Round 3](load-speedup-3-report.md) · Commits `1ea3d765`, `24630ae8`, `8c782439` · `git show 8c782439:docs/handover/loader-speedup-report.md`

| Deployment | 0.16.0 | Prototype |
|---|---:|---:|
| Unchanged, one or two generations | 1.86–2.10 s | 0.30–0.38 s |
| Updated package, identical payload | 11.15–12.0 s | 1.95–2.22 s, then 0.84–0.85 s on the next such update |
| Updated runtime DLL | 13.35–13.76 s | 5.90–6.00 s, 0.48 GB additional payload space versus 1.46 GB |

**Proposal** **L1, unchanged start.** Read-only deployment checks would list each folder once, discard listings on every write and query ambiguous names, incomplete listings and private payload files directly. Reads of identical journal bytes would share one parse, including the read under lock.

**L2, package update.** Today folder reuse requires the same manifest digest. The port would reuse a current or previous payload folder of the same package when paths, sizes and recorded hashes match, or hard-link matching private payload files into staging and extract the rest. ADR 0244 calls the folder match exact. The prototype compares journal entries and accepts a changed timestamp if the hash matches. The port would check for extra files on disk and require the timestamps activation expects. The timings precede these safeguards. [Deployer](../../loader/core/src/deploy.cpp) · [Activation plan](../../loader/core/src/activate.cpp) · [Activation checks](../../loader/proxy/runtime.cpp)

**What stays as it is** Extraction checks size, GMA CRC where present and manifest SHA-256. Activation checks size and time for the whole runtime, layers and overrides. ADR 0242's read-ahead serves map loads. Its cold-map gain was unmeasured in round 3. [ADR 0014](../decisions/0014-r1-hardening.md) · [ADR 0242](../decisions/0242-what-a-load-reads-read-ahead-for-the-next.md)

**Alternatives considered** L1 alone would keep independent rollback files across package updates. Copying identical bytes costs writes and disk space.

**Risks and containment** A file open for writing or changed through another link can leave stale directory metadata. Destructive moves would recheck paths and hashes. Same-size, same-time edits can escape ordinary checks. Editing a shared file can damage both generations. Detected damage would require extraction or refusal of rollback. Failed links would revert to extraction with a space check. A torn update would recover from journaled intent. [ADR 0007](../decisions/0007-transactional-deployment.md)

**For the user to decide** Adopt L1 and L2 with payload-only sharing (recommended), or L1 alone for independent rollback copies?

**Compatibility** Both routes would use the existing journal. The client and VR modules link the core and would need fresh build records. The package would keep schema 1, its loader minimum and reviewed recipes.  
**Update resistance** Unfamiliar filesystem results would fall back to direct queries or extraction. Failed activation checks would leave the renderer vanilla.  
**Tests** Unit tests would compare listings and direct queries. Synthetic games would cover edits, extra files, unsupported links, interruption, rollback and `nlctl status --verify`. PoC trials on both routes would time warm and cold starts separately from updates.  
**Size** Medium. Filesystem, deployer, journal, CLI, linked modules and tests.

## 3. Subscriptions per Steam account

**Problem** Discovery finds the game's library directly or through `libraryfolders.vdf`. An allowlisted Workshop ID with an installed archive qualifies. For content, any nonzero subscriber in `appworkshop_4000.acf` counts. Nine installed items in the field belonged only to other accounts. The shared record lagged an unsubscribe by 13 minutes. Six Steam-disabled items stayed installed. ADR 0188 says GMod stopped writing `garrysmod/cfg/addonnomount.txt`. ADR 0189's PoC shows GMod's Disable still writes it. Steam's per-account switch is separate. Today's RTX package mirrors it into GMod's shared file, disabling RTX for everyone. [Discovery](../../loader/core/src/discovery.cpp) · [Research](../RESEARCH.md#unsubscribing-on-a-computer-with-several-steam-accounts-2026-11-11-claude) · [ADR 0188](../decisions/0188-unsubscribing-with-the-loader-already-installed.md) · [ADR 0189](../decisions/0189-steams-per-account-switch-turns-rtx-off.md)

**Proposal** Startup would read `SteamPath` and nonzero `ActiveProcess/ActiveUser` from Steam's current-user registry key, validate app 4000, `publishedfileid` and `disabled_locally` in `userdata/<account>/ugc/4000_subscriptions.vdf`, then recheck the account. Only listed, enabled items would qualify. GMod's own disable list would still win. Disable would retain a rollback copy. Confirmed absence would use ADR 0025's removal without rollback. Another subscriber could redeploy from the shared archive under `workshop/content/4000/<id>`. The shared ACF would still supply installed version and time. [Existing reader](../../loader/client/steam_switch.cpp) · [ADR 0025](../decisions/0025-unsubscribe-removes-the-package.md)

**What stays as it is** The subscribed-content switch and ADR 0027's path and file-type rules would still govern content. Native Workshop code would require both subscription and allowlisting. Local and development sources keep their explicit permissions. Steam files stay read-only. [ADR 0027](../decisions/0027-content-packages-from-any-subscription.md) · [ADR 0111](../decisions/0111-content-packages-only-from-subscribed-items.md)

**Alternatives considered** Filtering the shared `WorkshopItemDetails/subscribedby` would retain its lag and miss local disables. The Steam API starts after discovery.

**Risks and containment** Unreadable, contradictory or changing records would mean *unknown*. The loader would admit no Workshop installs or updates, temporarily withdraw exposed loader-owned roots through the journal and retain recovery copies and edits. It would defer a conflicting second start while another game prevents withdrawal. Last-good activation and CLI rollback would recheck eligibility. An enabled subscription with an incomplete download could keep its verified generation. [Startup](../../loader/core/src/startup.cpp)

**For the user to decide** Require active-account eligibility for allowlisted Workshop items too (recommended)? Withhold Workshop packages and retry next start when the account is unknown (recommended)?

**Compatibility** On both routes, a status capability would retire the notice and shared-file workaround only for new loaders. 0.14.0–0.16.0 would keep both. Existing GMod disable entries would stay until cleared in GMod. No manifest or recipe change is needed.  
**Update resistance** An unfamiliar Steam format or registry layout would log the unknown result and permit vanilla once managed roots are withdrawn.  
**Tests** Unit fixtures would cover empty, conflicting, truncated and wrong-app lists. A synthetic game would alternate accounts, include a server download and interrupt a switch. Both PoC layouts would exercise disable, re-enable and unknown states with fixture records.  
**Size** Medium. Discovery, account reader, startup, rollback, companion and tests.

## 4. Small fixes bundle

**Problem** A failed first install leaves no package to explain it. Early crashes precede package diagnostics. Other candidates concern tool errors, stale instructions and performance settings.

**Proposal**

- **First-install disk space · small.** The localized window would say “RTX could not be installed,” show the drive, staging bytes, 64 MiB reserve, free space and amount to free before restarting, and offer **Continue without RTX**. Mid-write disk-full errors (112/39) would show known figures. Updates already have a companion card. [ADR 0260](../decisions/0260-the-package-says-when-the-disk-is-too-full-for-updates.md)
- **Windows Error Reporting snapshots · small.** The first safe enabled callback would disable crash and hang snapshots, including with RTX off. The measured spike was 22–26 GB. The menu-time guard treats unreadable flags as zero. The early call would skip then, preserve flags and dumps, and try crash-only where needed. [ADR 0142](../decisions/0142-no-crash-snapshot-of-the-game.md) · [Guard](../../engine_guard/crash_report.cpp)
- **Faulting module · small.** The crash dialog would show module basename and offset from a local event or dump matched by PID, image and time. Ambiguous evidence would leave the existing message. The fault location can be the game's crash handler. [ADR 0083](../decisions/0083-external-exit-observer-from-the-proxy.md) · [Formatter](../../loader/proxy/exit_report.cpp)
- **Running-game check · medium.** R27 saw another install block deployment. Exited processes are already skipped. A live loader claim bound to PID, creation time and install root would resolve an inaccessible game with a participating loader. A proven foreign game would allow deployment. An unknown live game would still defer writes and say why. [R27](R27-report.md) · [Deployer](../../loader/core/src/deploy.cpp)
- **Long paths in nlctl · small.** At 260 characters an unprefixed attribute read can return `INVALID_FILE_ATTRIBUTES`, whose link bit is set. Long-path-aware enumeration and explicit error checks would let builders use deep paths and still reject links. Runtime activation retains its separate `MAX_PATH` check. [Report](perf-round-1-report.md#found-on-the-way) · [Reader](../../loader/core/src/package.cpp)
- **Multiplayer notice · small.** R23's replacement never merged. Removing R20's suppressed handler and labels would preserve the reminder and bridge. The README would describe the Lua card's separate dismissal button. Packages predating that card would lose the fallback. [ADR 0133](../decisions/0133-the-multiplayer-notice-in-the-companion.md) · [Handler](../../loader/proxy/ui/mainmenu.js) · [README](../../dist/README-native-loader.txt)
- **Processor set · medium.** On one CPU, one chiplet made four characters 20% faster and gm_csgoagency 4% slower. A process-local CPU selection would be optional. Windows scheduling would be the default and fallback on changed hardware. [Roadmap, “Seen in passing”](../ROADMAP.md)
- **Low-memory GPU default · small.** Low tier requests `rtx.lowMemoryGpu` even on a class-limited 12 GB RTX 3060. Runtime Auto already uses 8 GiB. The automatic tier and fallback would use dedicated VRAM for this flag alone (on at 8 GiB or less). Larger cards could retain texture detail. Manual overrides would win, and unknown adapters would keep their fallback. [ADR 0064](../decisions/0064-performance-tier-defaults.md) · [Tier selection](../../loader/core/src/performance.cpp) · [Low tier](../../packages/runtime/layers/low.conf)
- **DirectX level from the early view · omit (small duplicate).** The verified package prelude already reports the launch level and exposes the real level. ADR 0246 says remote testing was outstanding. The later dedicated-server test confirmed it worked where the local early view never ran. Moving it would lose coverage. [ADR 0246](../decisions/0246-the-directx-level-servers-see.md) · [Remote test](multiplayer-dxlevel-report.md#a-remote-dedicated-server-2026-11-18)
- **Accelerator with RTX off · medium.** ADR 0140 asked for acceleration by default. The combined package hides `nlloadaccel` and its autorun requires live RTX. A separate opt-in for faster RTX-off lookups would expose only the allowlisted owner's verified accelerator folder and authorize its modules at menu startup for this process. The off switch, crash-loop guard and self-test would apply. Failed RTX starts would grant nothing. [ADR 0140](../decisions/0140-the-load-accelerator.md) · [Autorun](../../fs_accel/addon/lua/autorun/!!!!!nlloadaccel.lua)

**What stays as it is** Steam files, launch options, user edits and Remix `user.conf` keep their protections. The package's update and multiplayer notices still serve released loaders.  
**Alternatives considered** The diagnostic and maintenance fixes could ship alone.  
**Risks and containment** Optional settings would use loader-specific state. An unavailable diagnostic would cost only that detail.  
**For the user to decide** Take the first six fixes plus the VRAM default (recommended)? Offer processor selection and non-RTX acceleration separately, both default-off (recommended)? Keep DirectX reporting in the package (recommended)?

**Compatibility** Only capable loaders on either route would grant the accelerator permission. The shared manifest and reviewed recipes would still serve 0.14.0–0.16.0.  
**Update resistance** Changed game imports or layout would disable acceleration. Missing Windows APIs would leave system behavior intact. Faults before either callback remain outside snapshot coverage.  
**Tests** Unit cases would cover space, reporting flags, event attribution, process races, CPU sets and VRAM thresholds. Synthetic games would exercise full disks, deep paths, links and absent APIs. PoC sessions on both routes would check dialogs, CPU choices and RTX-off lookups against stock, including loader-off starts.  
**Size** Medium overall. Proxy UI and observer, core, accelerator, README and tests.

## 5. Render recipes that survive a game update

**Problem** The loader applies the package's seven byte patches to engine DLLs as they are mapped ("render recipes": without them the renderer divides by zero or stops with an error under Remix). Without `-insecure` it applies a module's set only when the set's digest equals one of four compiled into the loader (ADR 0052's review exception), and the manifest's strict parser allows one set per module and no new key. So a recipe can change only together with a loader release. The main-branch work met this at once: on the default and dev branches four of the seven patterns do not occur, because the same code is compiled differently there, and the package cannot carry their variants for any released loader. [ADR 0052](../decisions/0052-scoped-rtx-multiplayer-bootstrap.md) · [Recipe check](../../loader/client/catalog.cpp) · [Report](main-branch-report.md) · [The guard's recipes](../../engine_guard/render_recipes.cpp)

**What the package does meanwhile** The engine guard, a module of the package, applies the classic line's variants of the four recipes itself ([ADR 0309](../decisions/0309-the-packages-native-modules-on-both-engine-lines.md)): in RTX sessions, on that line's engine only, with the loader's own exactly-one-match rule and the other threads stopped for the write. The package can follow a game update that way, at the cost of a later moment: the guard is opened when the menu's Lua starts, the loader patches when the DLL is mapped.

**Proposal** The next loader would accept a recipe set that the project has signed, instead of one whose digest it has compiled in: the package would carry `native/render-recipes.json` (the sets, for any number of engine builds) and its signature, a payload file like any other, which released loaders ignore; the loader would check the signature against a public key it carries (the key design 1 needs) and apply the sets as modules are mapped, each pattern still required to occur exactly once. The seven recipes in the manifest would stay as they are for 0.14.0 to 0.16.0. Signing would be a release step with the review ADR 0052 asks for.

**What stays as it is** Other packages' patch sets still need `-insecure`. A recipe is bytes for bytes, never code. `patch_sets.allow_rtx_render_patches` stays the player's off switch for all of it.

**Alternatives considered** Keep digests and release a loader for every recipe change: no new trust, but a game update that moves these bytes breaks RTX for every player until a loader release, which is what the user asked to avoid. Leave new recipes to the engine guard for good: no loader change, but later application, in a process whose other threads must be stopped for each write.

**Risks and containment** The signing key becomes a second thing to protect, as in design 1; a signed set that is wrong can be withdrawn by a package update, since the loader takes the newest signed file. A missing or bad signature would mean no recipes from that file, the manifest's seven as today, and a line in the log.

**For the user to decide** Signed recipe sets in the next loader (recommended, with design 1's key), or digests as today with the engine guard covering new engine builds?

**Compatibility** Released loaders ignore the new file. The guard's own application would stand down where the loader has applied a set (the pattern no longer occurs).  
**Update resistance** This is the design's purpose: a game update that moves the patched bytes would need a package update, not a loader release.  
**Tests** Unit tests for the file's format, the signature and the exactly-once rule; synthetic games with a signed, an unsigned and a tampered file; PoC sessions on both lines.  
**Size** Small to medium, shared with design 1's signature code.