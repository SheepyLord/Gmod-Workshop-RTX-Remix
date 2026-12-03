# 0313. Workshop packages follow the signed-in Steam account

- **Status** Accepted 2026-12-02. The user approved the designs with “With Codex, please built all items recorded in the loader-next-designs.md”.
- **Scope** Loader discovery, deployment selection, recovery, CLI and the companion menu. Design 3 of [the next loader designs](../handover/loader-next-designs.md).

## Context

Steam keeps a downloaded Workshop archive on a shared computer while another account subscribes. Its shared Workshop record can also contain an item downloaded at a server's request. Steam records its own per-account disable switch separately from GMod's Addons list. The companion for 0.16.0 explains an unsubscribe and mirrors Steam's disable into the game's shared list. As a result, one person's switch can turn RTX off for everyone using the install. [ADR 0111](0111-content-packages-only-from-subscribed-items.md) · [ADR 0188](0188-unsubscribing-with-the-loader-already-installed.md) · [ADR 0189](0189-steams-per-account-switch-turns-rtx-off.md)

## Decision

Both startup routes use one reader in `nl_core`. It binds advapi32 from System32 outside the loader lock. It reads `SteamPath` under the current user's Steam key and the nonzero DWORD `ActiveProcess/ActiveUser`, then reads `userdata/<account>/ugc/4000_subscriptions.vdf` under that Steam folder. It reads the account again after the file. A changed or unreadable account makes the entire result unknown. The RTX client module uses the same reader through its existing item-state functions. Local-only starts outside a Workshop library can skip this lookup. [Reader](../../loader/core/src/account_subscriptions.cpp)

The file must identify app 4000. Each numbered entry must identify a decimal published file ID. An absent local switch or `"0"` means enabled and `"1"` means disabled. Equal entries agree. A contradictory entry invalidates the whole list, including earlier entries. An ordinary account folder with no file for this app establishes an empty list. A missing account folder, link, access failure, file over 4 MiB, wrong app, malformed or unfamiliar list gives unknown. The subscription reader uses strict KeyValues parsing because a truncated key can otherwise look like the end of a valid list.

| Item state for this start | Deployment decision |
| --- | --- |
| Enabled | Consider the source under its existing permissions. A download in progress can keep its verified committed generation. |
| Disabled | Withdraw the package through the journal and retain its rollback copy. |
| Not listed | Withdraw it as an unsubscribe. The removal transaction discards its rollback copy. |
| Unknown | Admit no Workshop installs or updates. Withdraw loader-owned roots as for a disable, preserving recovery copies and the player's edits. Read Steam again at the next start. |

GMod's own `garrysmod/cfg/addonnomount.txt` takes precedence. The native allowlist, content file rules and `allow.subscribed_content` still apply. Content discovered outside the allowlist also needs the shared record's subscriber evidence. The shared record supplies installed version and update time. An account that enables a withdrawn item can use the same shared archive at its next start. Local archives and development folders retain their explicit permissions. [Discovery](../../loader/core/src/discovery.cpp) · [ADR 0025](0025-unsubscribe-removes-the-package.md) · [ADR 0027](0027-content-packages-from-any-subscription.md)

The running-game check defers a conflicting withdrawal. The other game's deployment stays intact. The starting process checks the actual committed generation before using it, including a fresh check for last-good activation. A refused generation supplies no runtime, client bootstrap or module dependencies to that start. CLI rollback checks the target before planning and again under the deployer lock before the first write. A disabled, absent or unknown Workshop item cannot return through rollback. The startup report records its deployment error if another game prevented the withdrawal. [Startup](../../loader/core/src/startup.cpp) · [CLI](../../loader/cli/nlctl.cpp)

Schema 1 gains the optional `workshop.account` setting. The default `"required"` applies this decision. Explicit `"off"` uses 0.16.0's shared-record decisions, including its rollback policy. Unknown keys and other values are errors. This escape extends the proposal because an unfamiliar Steam format otherwise turns RTX off for everyone affected until the loader is updated. The player can recover immediately by choosing the shared policy. The shipped default config needs no new key. [On-disk layout](../ON_DISK_LAYOUT.md)

The account result and each Workshop candidate's item state and reason appear in the existing deployment notes in `status.json` and the loader log. These diagnostics carry neither the account number nor the private Steam folder. The loader's panel gives one localized reason when the RTX item is off, absent or unknown. For an unreadable list the text names the config escape. The capability `account-subscriptions` retires the companion cards and the shared-list workaround. Without that capability the companion keeps its 0.16.0 behavior. A disable entry an earlier workaround wrote stays in GMod's list until the player enables the item in Addons. [Menu script](../../companion/nativeloader/lua/nativeloader/menu/unsubscribed_notice.lua.md)

## Consequences

On a shared install an account change can require deployment before the game starts. The archive remains available to other subscribers. The normal journal protections apply to adopted files, create-only edits and copies of files the player changed. Account eligibility grants no additional native permissions.

The account reader and enforcement do not depend on the Steam API or game offsets. Test-only objects supply a fixture Steam folder, account and second-read value to synthetic binaries. The distributed DLLs and CLI use the system reader. Tests run on both startup routes. This round used synthetic hosts instead of the proposal's PoC runs, as required by the worker brief. [Host tests](../../loader/proxy/tests/account_subscriptions.py.md)

The deployer currently holds or replaces a whole generation. When a mandatory withdrawal and an unrelated unreadable source coincide, the withdrawal takes priority and an eligible package can also move into recovery. A rollback hold whose saved set exactly matches the newly filtered plan can keep ineligible roots on disk. Startup checks withhold activation in that case. After a disable has already withdrawn a package, a later confirmed unsubscribe can leave its older backup on disk. CLI rollback still refuses it. The integration handoff identifies the locked-deployer changes needed to finish these three cases.

## Considered and not built

Filtering solely on `subscribedby` retains the lag and misses Steam's local switch. Waiting for the Steam API would defer this decision until after deployment. Mirroring the switch again would keep its cross-account effect. Clearing an old shared disable automatically could override a deliberate choice in GMod. This change adds no account cache, private account log, Steam-file write, package manifest key or version comparison.
