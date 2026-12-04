# mainmenu.js

Independent parts, appended to the stock control.Menu.js by the loader's exact read redirect.

**The verified RTX multiplayer bootstrap trigger** (ADR 0052). When the loader sets
`window.NativeLoaderClientBootstrap` (the committed generation holds the `gmsv_nlrtxclient` helper),
it runs `require( "nlrtxclient" )` once through the menu's Lua bridge, waiting up to two minutes
for that bridge. It does not depend on the diagnostics panel or its data, and the loader installs it
even when the stock menu controller the overlay decorates has changed (a GMod menu update): that
view carries only the trigger, with a startup note
([ADR 0056](../../../docs/decisions/0056-guard-and-startup-fallbacks.md)).

**The display-only diagnostics panel**, appended only beside the stock menu controller. Shows OS,
CPU/logical threads, physical RAM, graphics adapters/VRAM, the game's own version/branch (the default branch,
which GMod's `BRANCH` calls "unknown", is shown as "main"), loader
version/file SHA-256 and deployed native package versions/manifest SHA-256. Hashes are
abbreviated visually, available in hover text and copied in full by the explicit copy button.
The panel appears on the main-menu home screen only and follows the menu language. Values use
textContent, never HTML. No upload, automatic URL opening, startup-log reading or disk writes.
The project link and clipboard functions run only on a click. Labels are in labels.json;
layout/style and project URL are edited here. Compiled into winmm.dll through CMake.

## R6 performance tier

Shows one localized line for the effective performance tier and source (automatic, config override
or built-in fallback) only when an adapter description and a listed tier layer are present.
Startup prepares its data after tier writes; failed/vanilla activation has no tier row. High and
pre-R6 medium have no tier layer and no row. Read-only previews apply the rendering-recipe gate.
It never consumes GPU diagnostics or reads stale status.
The new non-English tier/source translations in `labels.json` are agent-written, awaiting review;
JSON catalogs do not permit comments. Inputs/outputs and exit behavior are unchanged.

R6 adds local failure and memory notices in all seven languages. On the visible home panel, a
bounded request through the stock Lua bridge runs the embedded `read_notices.lua` and receives only
this process/start's `previous_session` and latest system commit snapshot. A failure other than
clean/unknown names what happened and its local evidence folder (or that saving failed). Both are
included by the existing explicit copy button.

Before the first map, a fresh commit snapshot (at most 30 seconds old, allowing five seconds of clock
skew) shows the warning below 32 GiB of commit limit or above 70 percent used. Text explains the risk,
a system-managed page file on a drive with room, and closing other programs. A visible warning is
acknowledged only in the menu Lua realm, keyed by PID plus process creation time, so page reloads do
not repeat it. It disappears when leaving home; language changes translate a still-visible notice.
No warning is consumed while hidden or shown after a map. Local read retries are bounded to 120 at
most once per second. Missing/stale/other-process data quietly gives no memory warning. These reads
and the acknowledgement perform no network actions or filesystem writes.

## Loader update reminder

On the RTX home menu, the panel checks the verified release record's two fields, version
and project URL before displaying the reminder. Later dismisses it for this start. The
version-specific dismissal uses the menu's cookie store. The Lua card in the companion
handles server navigation. Its call to `NativeLoaderReceiveMenuState` still supplies the
session token and update choices. The client bootstrap uses the stock Lua bridge independently.

The diagnostics panel shows a single translated line when the RTX Workshop item is off for the signed-in Steam account, absent from its subscriptions, or withheld because its subscriptions could not be read while `workshop.account` is `"required"` (that line names `"auto"` as the way out). An `"auto"` start whose list could not be read runs as loader 0.16.0 does and shows no line: its reason is in the start's report and log. The current start supplies the state, including at a first start before any package has deployed.

The optional native review controls use a boolean from the current menu module. Both issue the same constant, argument-free call to `NativeLoaderRTXClient.ReviewUpdate()`. Review appears in the release reminder. A quiet diagnostics link is available on the home panel while the reminder is closed. The native dialog owns release selection, downloads and install consent.

ADR 0323: `loader_update` in the diagnostics data (an update the RTX package delivered, already judged by the loader) opens the reminder at once, also without a package release record, and only then does the reminder carry Review update, which calls `NativeLoaderRTXClient.ReviewUpdate()` (the delivered files, no network). The panel's link is the explicit check: `NativeLoaderRTXClient.CheckUpdate()` when the menu module has it (the package's offer and GitHub's release), otherwise `ReviewUpdate()`.
