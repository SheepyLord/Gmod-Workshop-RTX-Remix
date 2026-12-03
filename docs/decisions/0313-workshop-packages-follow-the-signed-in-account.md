# 0313. Workshop packages follow the signed-in Steam account

- **Status** Accepted 2026-12-02. The user approved the designs with “With Codex, please built all items recorded in the loader-next-designs.md”. After an independent review of the first build, the lead changed the handling of an unreadable account, of an item the account does not list and of the capability (see [Departures](#departures-from-the-brief-and-the-design)), for the user's standing requirement that the loader keep working after an update.
- **Scope** Loader discovery, deployment selection, recovery, CLI and the companion menu. Design 3 of [the next loader designs](../handover/loader-next-designs.md).

## Context

Steam keeps a downloaded Workshop archive on a shared computer while another account subscribes. Its shared Workshop record can also contain an item downloaded at a server's request. Steam records its own per-account disable switch separately from GMod's Addons list. The companion for 0.16.0 explains an unsubscribe and mirrors Steam's disable into the game's shared list. As a result, one person's switch can turn RTX off for everyone using the install. [ADR 0111](0111-content-packages-only-from-subscribed-items.md) · [ADR 0188](0188-unsubscribing-with-the-loader-already-installed.md) · [ADR 0189](0189-steams-per-account-switch-turns-rtx-off.md)

Healthy installs cannot always tell the loader which account is signed in or what it subscribes to: the game started while Steam is closed (Steam writes `ActiveUser` 0 when it exits or signs out), a list Steam rewrites while the loader reads it, a Steam client that changes its files or registry, Proton. The design treated all of these as *unknown* and withdrew the Workshop packages; the review showed that this turns RTX off, with two full deployments, for players whose installs are fine.

## Decision

### The reader

Both start-up routes use one reader in `nl_core`, read once per start and used everywhere in that start. It binds advapi32 from System32 outside the loader lock. It reads `SteamPath` under the current user's Steam key and the nonzero DWORD `ActiveProcess/ActiveUser`, then `userdata/<account>/ugc/4000_subscriptions.vdf` under that Steam folder, then the account again. The RTX client module uses the same reader through its existing item-state functions. [Reader](../../loader/core/src/account_subscriptions.cpp)

The reader tolerates what it does not need. The file must hold one `subscribedfiles` block that names app 4000; values beside it, scalars beside `appid` (such as `time_last_updated` or one a later Steam adds) and unknown fields in an entry are ignored, and a block without an item identifier under a key that is not a number is not a subscription. Each entry's `publishedfileid` is a decimal id; an absent local switch or `"0"` means enabled and `"1"` disabled. What can be attributed to one item makes only that item unknown: an unfamiliar switch value, or two entries for one item that disagree. What cannot makes the whole list unknown: a numbered entry without a readable identifier, a parse error, a wrong or repeated app, a file over 4 MiB. An ordinary account folder with no file for this app is an empty list. The folders on the way to the file may be junctions (players move Steam's folders with them); the file itself must be an ordinary file. Limits stay: 4 MiB, the parser's nesting limit, strict syntax.

A read that fails for a reason that may pass within moments — the file changed between the reads (size or time), it was incomplete, empty or locked, or the signed-in account changed between the two registry reads — is read again after 20, 40 and 80 ms: at most four reads and 140 ms of waiting, and only in that case. A closed Steam, a missing account folder, a wrong app or an oversized file are not read again.

### The setting

Schema 1 gains the optional `workshop.account`, with three values; unknown keys and values are errors, and the shipped default config needs no key.

| Value | The account and its list can be read | They cannot be read (or the item's entry cannot) |
| --- | --- | --- |
| `"auto"` (default) | They decide, with the rules below. | This start is exactly 0.16.0's (the shared record alone). Nothing changes on disk because of the account. The start's report and the loader's log say that the account's list could not be used and why, in words. |
| `"required"` | They decide, with the rules below. | No Workshop package is activated, installed, updated or removed in this start; the game starts without them and the next start asks again. Nothing is withdrawn on disk: the candidates carry a problem, so the deployer keeps the last good generation, and start-up withholds its activation and hides its add-ons. |
| `"off"` | Always 0.16.0's policy, including its rollback, and the account is never read. | |

### When the list decides

| Item state for this start | Deployment decision |
| --- | --- |
| Enabled | The source under its existing permissions and 0.16.0's rules, including ADR 0025's removal of an item Steam lists nowhere whose folder is gone. A download in progress keeps its verified committed generation. |
| Disabled | Withdrawn through the journal with its rollback copy, as GMod's own Disable. |
| Not listed | The same as disabled: withdrawn with its rollback copy. Removal without one stays governed only by 0.16.0's rule for an unsubscribed item (Steam's shared record and the missing folder, [ADR 0025](0025-unsubscribe-removes-the-package.md), [ADR 0111](0111-content-packages-only-from-subscribed-items.md)). The account's list alone only ever causes reversible changes. |
| Unknown (one item) | As if its list could not be read: 0.16.0's policy for it under `"auto"`, left as it is under `"required"`. |

GMod's own `garrysmod/cfg/addonnomount.txt` takes precedence. The native allowlist, content file rules and `allow.subscribed_content` still apply, and content discovered outside the allowlist also needs the shared record's subscriber evidence. The shared record supplies installed version and update time. An account that enables a withdrawn item gets it back from the same shared archive at its next start. Local archives and development folders retain their explicit permissions. [Discovery](../../loader/core/src/discovery.cpp)

A withdrawal is the player's decision, like a disable, and it is deployed at once: when a still-eligible deployed package's source is unavailable at that moment (its download is in progress), that package is carried into the next generation exactly as it is and only the withdrawn one goes (departure 5 below, and the three cases under Consequences). Only where carrying is not possible does the deployer keep the whole last good generation, as 0.16.0 does for GMod's Disable, and the withdrawal waits for the next clean start. In such a start, and after a carried deployment that failed and was undone, a content-only package whose withdrawal waits does not keep RTX off (the report says the withdrawal was deferred); a native one (the RTX package itself switched off) withholds activation. So an item's withdrawal never takes RTX away while RTX's own item only waits for its download.

The running-game check defers a conflicting withdrawal; the other game's deployment stays intact, and the starting process checks the actual committed generation before using it, with the start's one reading. A refused generation supplies no runtime, client bootstrap or module dependencies to that start. CLI rollback checks the target before planning and again under the deployer lock before the first write; a switched-off or unlisted Workshop item cannot return through rollback, nor any Workshop item under `"required"` when the account cannot be read. With `"off"`, an unreadable config or an invalid journal, `nlctl rollback` is 0.16.0's rollback unchanged. [Startup](../../loader/core/src/startup.cpp) · [CLI](../../loader/cli/nlctl.cpp)

### What the player and the package are told

The start's report (`status.json`) and the loader's log carry, in `deployment.notes`, one `Workshop subscriptions:` line (`known`, `not used` with the reason for an `"auto"` start that fell back, `unknown` with the reason for a `"required"` start that left the packages as they were, `off`, `not checked`) and one `Workshop item <id>:` line per Workshop candidate. They carry neither the account number nor Steam's folder. The main menu's panel shows one localized line only when RTX is off because of the account: switched off for this account, not subscribed with it, or (only under `"required"`) its subscriptions could not be read, naming `"auto"` as the way out. An `"auto"` start that fell back shows nothing on the panel. [On-disk layout](../ON_DISK_LAYOUT.md)

The capability `account-subscriptions` in `status.json` tells the package that the loader applied the account's list in this start: it is written only when the setting is not `"off"` and the account and its list were read and used. With `"off"`, in an `"auto"` start that fell back and in a `"required"` start that left the packages as they were, it is absent, and the companion keeps its 0.16.0 workaround (ADR 0189's mirror into GMod's list) and cards (ADR 0188). A disable entry an earlier workaround wrote stays in GMod's list until the player enables the item in Addons. [Menu script](../../companion/nativeloader/lua/nativeloader/menu/unsubscribed_notice.lua.md)

## Departures from the brief and the design

By the lead's decision after the review (2026-12-02), for the user's standing requirement that the loader keep working after an update, these points depart from the worker's brief and from [design 3](../handover/loader-next-designs.md#3-subscriptions-per-steam-account):

1. An unreadable account no longer withdraws anything. The design's *unknown* (withhold and withdraw exposed roots) became two settings: `"auto"`, the new default, runs as 0.16.0 for that start; `"required"` (the brief's default) withholds without withdrawing.
2. An item the account does not list is withdrawn reversibly, as a disable, instead of with ADR 0025's removal; removal stays with 0.16.0's rule.
3. The reader ignores what it does not need, makes one unclear item unknown rather than the whole list, accepts junctions on the way to the file and reads a changing list again within 140 ms.
4. The capability belongs to a start that used the list, not to the binary.
5. A withdrawal by the user (the account's switch or list, GMod's Disable, an unsubscribe) does not wait for a clean start when another eligible package's source is unavailable: that package is carried forward unchanged and the withdrawal is deployed at once. Only when carrying would put a file of the plan over the carried package, deploy a package of its id from another source or give the generation a second runtime or ReShade package is the generation kept and the withdrawal left for the next start, as 0.16.0 does with GMod's Disable.

## Consequences

On a shared install an account change can require deployment before the game starts. The archive remains available to other subscribers. The normal journal protections apply to adopted files, create-only edits and copies of files the player changed. Account eligibility grants no additional native permissions. A Steam client that changes its files or registry gives `"auto"` players 0.16.0's behaviour, not RTX off; only `"required"` players see the panel's line, and the per-account switch then works again through the companion's workaround, since the capability is absent.

Under Proton or Wine, `SteamPath` may point into the prefix's own Steam folder without the account's `userdata`; that is a missing account folder, so `"auto"` runs as 0.16.0. Not verified on such a setup.

The deployer handles the three cases this leaves (the host test's checks 1-3, part of its ordinary run, and `test_deploy.cpp`).

- **A withdrawal while another package's source is unavailable** (a download in progress, a broken archive) is deployed at once. `startup::carried_forward` names the current packages `keep_last_good_reason` would have kept the generation for, minus the withdrawn ones; the deployment puts their package and file records into the next generation unchanged, with no step for their files and without checking them before the commit (they are not this run's placement: a carried package whose files are missing or edited is left as it is, a rollback to the generation before then refuses, and its source's next update plans normally). The withdrawn package goes to `previous` with its rollback copy as usual (an unsubscribed one without, ADR 0025). The generation is kept as before, and the withdrawal waits (the start's `deferred` note), when a planned package would place a root file where a carried package holds one, when the plan names a carried package's id from another source, or when the plan holds a runtime or ReShade package and a carried package is one too (a generation never has two). A carried run that fails and is undone reports `carried`, and start-up treats it as it treated `kept`.
- **The rollback copy of a package that was withdrawn and then unsubscribed** by 0.16.0's rule (`startup::unsubscribed_previous`) is pruned from `previous` in a transaction of its own (no step: its intent and its commit record) while the current generation stays; the clean-up deletes its files only while they are as recorded. That needs a candidate for the item, which exists for an allowlisted item in every mode, and for a subscribed content item only in a start that reads the account's list (`"auto"` or `"required"` with a readable list), where the list's not-listed item enters discovery. In `"off"`, and in a start whose list cannot be read, a content item's copy stays in `previous` until the next generation change, as in loader 0.16.0 (and, as there, a rollback may restore it).
- **A rollback hold never makes a withdrawal deploy the plan it held away from.** When the hold matches the plan and a current package is withdrawn (`startup::withdrawn_packages`), only the withdrawn packages are removed: every other current package is carried as the rollback left it, nothing of the plan is deployed, and the hold stays, so the next start is held again. A dry run reports the same changes as `planned` and writes nothing. B's running-game check comes first.

Every one of these writes goes through the deployer's transaction (intent, steps, barriers, commit record) and is covered by its interruption, failure and power-cut tests ([ADR 0312](0312-faster-unchanged-starts-and-package-updates.md#durability-of-a-transaction)). In `"off"` and in an `"auto"` start whose list cannot be read, the rules apply to GMod's Disable and to an unsubscribe confirmed by 0.16.0's own rule, which 0.16.0 also knows; the account's list itself takes no part there.

The account reader and enforcement do not depend on the Steam API or game offsets. Test-only objects (`NL_TEST_HOOKS`) supply a fixture Steam folder, account, second-read value and a rewrite during the read to synthetic binaries; the distributed DLLs and CLI use the system reader and contain none of those names. Tests run on both startup routes with all three settings; this round used synthetic hosts instead of the proposal's PoC runs, as required by the worker brief. [Host tests](../../loader/proxy/tests/account_subscriptions.py.md)

## What is built

The reader, its re-read and the three settings in `nl_core`; discovery's per-start and per-item policy (`account_policy`); start-up's notes, panel notice, one reading per start, the deferred withdrawal (now only when carrying forward would conflict) and the capability (`status::Report::account_subscriptions`); `nlctl plan`, `status` and `rollback`; the panel's line in seven languages; the companion's early return on the capability; local sources and development folders unchanged. Start-up and the CLI read the account whenever the config allows the list to take part and the start has a Workshop source: an allowlisted item (the shipped config allowlists one), a deployed or previous Workshop package, or a subscribed content folder. Not built: an account cache, a private account log, any Steam-file write, a package manifest key or a version comparison.

## Considered and not built

Filtering solely on `subscribedby` retains the lag and misses Steam's local switch. Waiting for the Steam API would defer this decision until after deployment. Mirroring the switch again would keep its cross-account effect. Clearing an old shared disable automatically could override a deliberate choice in GMod. Withdrawing everything on an unreadable account (the design's unknown) costs two full deployments around one unreadable moment and gains nothing, since without a runtime the RTX package's add-on folders are already hidden in memory. Deleting on a single "not listed" reading would cost a rollback copy and a full re-extraction for a list Steam has not written yet.
