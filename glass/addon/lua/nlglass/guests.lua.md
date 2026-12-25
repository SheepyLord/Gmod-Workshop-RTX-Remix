# guests.lua

MIT server file, included by `server.lua` and never sent to anybody. Whoever joins without this package knows no class `nlglass_pane`: their game drew nothing where a whole pane stopped
them (two games, 2026-12-24: stopped 22 units before it, on both sides, and nothing to see). While such a guest is there, each whole pane near them gets plates of the game's own glass.

- **Who**: whoever has the package asks for all panes as soon as they are in the map (`nlglass_sync` with 0, `ply.NLGlassFullSync`). Whoever has not asked twenty seconds after joining (`P.WAIT`) is a guest without it.
- **What**: up to four square plates (`glass_plate1x1`, `P.PLATES`) side by side along the pane's longer way, as large as fit in it (`P.Fit`); no shadow, not solid, never in a dupe. At most 96 plates, for the
  panes within 1,600 units of a guest, the nearest first. Everybody who has the package is never told of them (`SetPreventTransmit`), whoever joins with it later within a second.
- **When**: somebody joins, and twenty-one seconds later it is looked at who has the glass (`P.Look`): with everybody that is all; while a guest without it is there, once a second. In single player nothing runs. A pane that gives way, or goes, takes its plates along at once (`P.Gone`).

Seen in two games on 2026-12-25 (a host with the package, a guest without it): the plates stand over whole panes at the guest, none at the host, none at a broken pane; 0.2 s after a break nothing of them is left
and the guest walks through; with the guest gone, plates and timer are gone.

For the first twenty-one seconds after joining a guest still runs into whole panes unseen. A pane that is not a rectangle is covered roughly: the plates say that something closes the way, not what it looks like. No exit code, no files, no settings.
