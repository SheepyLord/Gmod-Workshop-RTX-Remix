# 0377. Workshop models listed before the scan's checks

- Status: Accepted 2026-12-08, for the user's report of the same day: the Model Hotloader's Workshop folder sometimes
  needed the library window's Refresh before it showed. Package only (`packages/model-hotloader`,
  `mmdhl/workshop.lua`).
- Changes one consequence of [ADR 0328](0328-scans-after-a-maps-start-take-a-share-of-each-frame.md): "the library
  reflects the scan's result when it ends". The scan's pacing is unchanged.

## Context

- The character library is first listed when `library.lua` loads, at the client Lua's start, before any Workshop
  package is known. `W.Origin` answers only for a model a mounted package provides (`W.provided`), so no entry has a
  Workshop origin then: the folder tree has no **Workshop** folder and the rows no Workshop badge.
- The Workshop scan starts a second after `InitPostEntity`. Its discovery (which packages are mounted, from which
  add-ons) is short. Its reconciliation looks at every file of every Workshop model, a size and a time, paced at 4 ms
  a frame since ADR 0328: about 2,000 looks and more than a minute in the user's game
  ([first-minute-stutter-report.md](../handover/first-minute-stutter-report.md), r6 and r7). Only when the
  reconciliation ended did it ask for the libraries to be listed again. Until then the window showed what it had
  listed at the map's start.
- The window's **Refresh** lists the library again and asks for a scan. Pressed after the discovery, it showed the
  folder at once: the user's way round it.
- Measured in the PoC ([dupe-workshop-folder-report.md](../handover/dupe-workshop-folder-report.md)), the library
  window opened right after `InitPostEntity`, one Workshop package (the shipped demo character): without the folder
  until the reconciliation's end; with each look at a model's file slowed to 150 ms, as on a slow disk, that end came
  many seconds later, and the folder with it.

## Decision

- A reconciliation started by a scan that found other packages than the libraries list (the first scan of a map, a
  subscription while playing) asks for the libraries' listing at its start, after `W.IndexReplacements` (which says
  which replaced models stay hidden) and before its paced checks. It is the listing the end used to ask for
  (`refreshLibraries`: one full listing a quarter of a second later), asked for once, not on a timer.
- At its end it asks again only when its checks changed what the libraries show: a model that became the player's
  (`adopted`), which takes its Workshop origin away. Models the checks queue for installing are listed as each one is
  in (`library.Add`, [ADR 0255](0255-workshop-models-install-several-at-once.md)), as before.
- A reconciliation from outside a scan (restoring deleted Workshop models) lists at its end, as before; a scan whose
  packages are the ones already listed lists nothing, as before.

## Consequences

- The Workshop folder and badges are there about a second after the map's start, however long the checks take.
- Still one full listing for such a scan (it moved from the end to the start), a second only when a model became the
  player's. Nothing runs on a timer.
- A model the checks find damaged is listed under its package while it is repaired, as it was at the end before: its
  record stays installed.

## Alternatives considered

- **A refresh after a delay, once or repeated** (suggested with the report): a fixed delay is too early for a slow
  disk and late for a fast one, and a repeated one costs a full listing each time (a tenth of a second in a library
  of two hundred, ADR 0255).
- **Listing at the start and again at the end**: a second full listing for nothing in the common case.
- **Labelling the listed entries without a full listing**: the listing also hides the models a replacement waits for;
  a second way of doing that is a second place to get it wrong.
