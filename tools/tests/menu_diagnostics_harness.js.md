# menu_diagnostics_harness.js

The update reminder runs against an Angular navigation fixture. It checks release ordering,
bounds, invalid or foreign URLs, all seven languages, Later, version-specific dismissal and
the process acknowledgement.

R7-B checks the full RTX package version/hash alongside a single content-package count,
with zero/one/four content packages in all seven languages, both displayed and copied.
The failure-summary loop includes the explicitly uncertain `likely_out_of_memory` reason.

Node standard-library test of the complete mainmenu.js in a small DOM/engine fixture. Checks
text-only insertion of hostile-looking values, full hashes on hover/copy, no automatic outbound
action, explicit project link, language/version updates, menu-home-only visibility and idempotent
installation. The `client_bootstrap: true` cases (`window.NativeLoaderClientBootstrap`) check that
the verified multiplayer bootstrap is requested exactly once per menu page, with the diagnostics
overlay and without its data (the view the loader installs when the stock menu controller
changed), that it waits for the Lua bridge and stops polling after a bounded number of attempts
([ADR 0056](../../docs/decisions/0056-guard-and-startup-fallbacks.md)). Run through
test_presentation_ui.py. No browser, clipboard, network or file writes. Exit zero on success,
nonzero on assertion failure.

R6 T1 checks the effective low/config tier row in all seven languages and hides it without an
adapter description or tier layer. Uses the production menu script and catalog.

R6 checks all five failure summaries and evidence-folder copying in all seven languages, warning
localization, once-per-start acknowledgement, language changes while visible, no repeat after
leaving home or reloading, no warning after a map, hidden notice handling, current-process/freshness
validation and bounded local-read retries. The Lua bridge is a recorded fixture: it never executes
game code or copies real diagnostics.

The reminder tests also pass the Lua card's state through the bridge and check that server
navigation installs no loader listener in the home or pause menu.

Every catalog is exercised with the three Workshop account reasons on an inactive and an active RTX session. The inactive panel must contain exactly one matching line.

The native review cases drive both controls in every catalog, check that no update request happens on display, and require the same fixed request with no arguments.

ADR 0323: a delivered `loader_update` opens the reminder with Review update and a review request; a release the package only knows of shows no Review update; a delivered version that is not newer or names another source shows nothing; the panel link issues `CheckUpdate()`.
