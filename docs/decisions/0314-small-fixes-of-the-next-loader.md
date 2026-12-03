# 0314. Six small fixes for the next loader

- Status: Accepted 2026-12-02. The user approved the designs with “With Codex, please built all items recorded in the loader-next-designs.md”.
- Applies to the next bootstrap on both supported routes and to the package tools. The released loader is 0.16.0.

## Context

A failed first deployment can leave the player with a vanilla game and no companion to explain what happened. The
bootstrap and its external observer can also act earlier than the menu's Lua. Three further issues concern package
builds in deep worktrees, ownership of the server-browser notice and the texture detail selected for some GPUs.
The six changes come from [design 4](../handover/loader-next-designs.md#4-small-fixes-bundle).

## Decision

### 1. Show the first-install disk shortfall

The deployer carries the requested staging bytes, the 64 MiB reserve and Windows' caller-available free and total
capacity. A first install that can fit on the volume gives the exact number of additional bytes to free. If the
runtime alone exceeds the volume or quota once the reserve is included, it is skipped. Its refusal survives a
successful replan that deploys other packages. The notice says “This drive is too small for RTX” with the sizes
and the larger-drive or quota remedy. If only the combined selection is too large, the notice also offers reducing
the selection. Windows write errors 112 and 39 show the known figures without guessing the space a retry would need.

An installed runtime ordinarily leaves its update notice to the companion. A pending transaction prevents the game
from activating that runtime, so the native window instead says “An interrupted RTX update could not be finished”.
A content-only generation still counts as a first RTX install. The global switches, disabled configuration or RTX,
and the loading-window off switch suppress the window. The button reads “Continue without RTX”. Both threads have
a 30-second deadline. The window uses the loading window's runtime bindings, per-monitor DPI and game language.
[Companion update notice](0260-the-package-says-when-the-disk-is-too-full-for-updates.md)

### 2. Set the process snapshot flags before deployment

The common safe callback validates the loader configuration, then resolves `WerGetFlags` and `WerSetFlags` from the
loaded kernel32 before package discovery. This covers enabled starts with RTX on or off. It adds only the crash
and hang snapshot-disable bits to successfully read flags. If Windows refuses both, it reads the flags again and
tries the crash bit alone where that would change anything. A process that never set a flag has no flag word, and
Windows answers "not found" (`0x80070490`) for it: that is every game before the loader runs, so it counts as an
empty word and the switch is its first write (the first build skipped it as unreadable, and no real start was
switched; found in the round's first game session, fixed the same day). Missing entry points or a flag word that
cannot be read for any other reason skip the write. The callback immediately appends the outcome through the handle that wrote this process’s log header,
and also keeps it in the completed report. A failed log write leaves startup free to proceed. The setting applies to the current process. WER reports, local
dump configuration and the user's other reporting flags keep their normal roles.
[Menu-time measurement and guard](0142-no-crash-snapshot-of-the-game.md)

### 3. Name the proven stop location

The observer uses the image path, PID, creation and exit times from its inherited process handle. Windows
Application Error event 1000 must match that identity by named fields. A dump must identify the PID, image and
creation time and place the exception address within exactly one module. The observation must fall within the
final two minutes, allowing up to five seconds for Windows to file an event after exit. Whole-second dump times
that start before process creation cannot establish a match.

A dump can identify where the process stopped only if its exception code agrees with the exit status or a matching
Windows Application Error event. A handled exception followed by a plain out-of-memory exit is insufficient.
Matching basenames (Windows case comparison) and offsets count once across events and dumps. Conflicting locations
or an unreadable candidate that could have contradicted a match withhold the extra line. The search continues
past such candidates. “The game stopped at” describes the observed address, which may lie in a crash handler.

Collection returns the SHA-256 of the receipt it published. Attribution checks that identity, the receipt marker
and the shared 512-entry and 512 KiB limits. It checks each eligible dump’s receipted size and SHA-256 on the same
read handle used for parsing. Supporting receipt entries spend no dump slots. The observer also looks for fresh
Windows dumps in the original crash, Sentry and GPU folders using the collector’s folder and depth rules. It
reads bounded header, identity, exception and module metadata in place. This lets it use a matching `.mdmp`
without adding that extension to the crash-folder archive policy or copying a large process image. Edited archives,
original files and the retention budget keep their existing protections.

Before signalling ready, the observer holds a read handle to this start’s log with full read, write and delete
sharing. It appends the outcome to that file by handle after checking its header, even if a new process has rotated
it. [Collector policy](0063-local-session-evidence-and-memory-telemetry.md) ·
[External exit observer](0083-external-exit-observer-from-the-proxy.md)

### 4. Read long and relocated package paths

Discovery checks the extended paths for allowlisted folders, archives, manifests and Workshop enumeration. A checked
GMA disk handle supplies size, container signature, index, reads and extraction, including LZMA decoding. Each
reader has its own cursor on the pinned file. The normal Steam update that renames an old item while a reader is
using it leaves that reader on the indexed version. An in-place writer must wait for the reader to finish.
The CLI takes both reported sizes from its opened archive. The runtime’s separate DLL activation limit still applies.

Workshop discovery follows directory relocation as in 0.16.0. An allowlisted item can live under a moved Workshop
tree or library. Its ID, subscription and single-archive rules still govern selection. The explicit local archive
allowlist also retains its existing parent-directory behavior. The builder refuses linked archive leaves. The
development-folder reader refuses a linked root or entries inside it. It visits at most 200,000 entries, descends
at most 64 levels and keeps its existing 100,000-file bound. Empty directories count as entries. A refusal names
the bound that stopped the walk. [Original long-path report](../handover/perf-round-1-report.md#found-on-the-way)

### 5. Let the companion own the multiplayer card

The loader menu drops its server-route listener, checkbox, dismissal-cookie read and seven obsolete keys in each
catalog. The verified client bootstrap and the process-token/update-state bridge remain available to the Lua
card. The card's “I understand, continue” opens the browser once, “Don't show this again” opens it and remembers
the choice, and “Back” returns to the menu. The distribution README describes these three buttons.

Workshop packages before **0.0.0-dev.20261109012903+a4e42ab9** (R23 and earlier) lack the Lua card and lose
the loader fallback when used with this bootstrap. The distribution item updates itself. A user deliberately
keeping an older offline copy can update that package to regain the notice.
[First published R24 package](../handover/R24-report.md#published-2026-11-09-utc) ·
[Companion card](0133-the-multiplayer-notice-in-the-companion.md)

### 6. Use dedicated VRAM for the automatic low tier

The low tier can be selected by GPU class alone. A 12 GiB RTX 3060 still gets its low-tier lighting and cache
budgets, with full replacement-texture detail. The classifier compares dedicated bytes before rounding. At or
below 8 GiB it selects `rtx.lowMemoryGpu = True`. Above that it selects `False`. The package's high and medium
defaults already leave this flag off. Non-NVIDIA adapters retain the runtime's Auto policy, which uses the same
8 GiB threshold. An unreadable NVIDIA memory size keeps the previous tier default.
[Performance tiers](0064-performance-tier-defaults.md)

For automatic low, after the package-layer copies and tier fallback have been prepared, the bootstrap atomically
writes the single setting for the current adapter to `native-loader/remix/vram.conf`. It writes fresh bytes on
every activation that lists it. The just-published file and its two directory names stay pinned while Remix can
consume its deferred settings. Rollback releases those handles. A simultaneous start that cannot publish its own
file falls back to the tier. Manual tiers use their authored defaults and the player's RTX settings retain their
higher priority. The effective plan supplies the reported reason after write failures, longer source paths or a
removed tier. Older on/off files play no part in this decision. The packaged tier copy stays byte-identical.
[Layer precedence](0062-loader-layers-performance-tiers-and-gpu-dumps.md)

## Consequences

The two proxies keep their KERNEL32-only imports. The first-install and stop-location messages ship in all seven
loader catalogs. These changes require no new manifest fields, status capability, runtime patch or indexed
package input. The new stage-space data is internal to the deployment result. Existing companions still read
the original failure wording on updates.

## Alternatives considered

An indefinite modal wait would leave an unattended first start stuck. Changing machine-wide WER policy would
also affect unrelated processes. Looking up crashes by executable name alone would mix different processes,
and a basename without a matching image path would mix installs. A short-worktree workaround would still reject
ordinary deep package paths. The unmerged R23 notice would return the text to the loader's release cycle.
Changing the shared low tier file would also change manual low on released loaders. The short defaults layer
keeps the packaged tier copy and its verified source identical.

During review the user chose release-compatible Workshop relocation, attribution from live dumps under the
existing evidence retention policy, and one fresh VRAM file at activation. Rejecting every junction above an
archive would break moved libraries. Preparing both VRAM values in advance let an unused file veto the selected
one. Counting agreeing sources separately obscured a proven address, while accepting a recent handled exception
could give an address unrelated to termination.

The running-game check, processor selection and acceleration without RTX are recorded in
[ADR 0315](0315-a-running-game-that-is-known-does-not-block-deployment.md),
[ADR 0316](0316-an-optional-processor-set-for-the-game.md) and
[ADR 0318](0318-the-load-accelerator-without-rtx-as-an-opt-in.md).
The package continues to report the launch DirectX level under [ADR 0246](0246-the-directx-level-servers-see.md).
