# library.lua

Client Model Hotloader library and request lifecycle. `RequestSpawn` validates a selected asset, combines local
spawn defaults with explicit options, includes the saved NPC-health choice in that one request, and waits for the
server's acknowledgement. The server must have the Hotloader's pooled channels for a spawn to proceed.

A placement writes the chosen character's settings and lists just its entry again through `library.Add`.
Both the next request and the list see the new size and player preset. The full refresh still handles
shared entries, missing and hidden characters, and edits other than placement settings.

The first single-player Workshop scan uses `PrepareWorkshopRefresh` while the initial inventory
is still current. The same listing code checks each manifest's size and time and reads the current
settings. The scan can yield between file calls. Only the final callback replaces the visible
inventory and sends `MMDHL.LibraryChanged`. Direct calls to `Refresh` still finish synchronously.

## What it keeps of a character (ADR 0514)

A decoded `manifest.json` is some 200 KB of tables, two thirds of them its bones: 143 MB for 737
characters. The list needs little of one, so a row (`library.Row(id)`, `library.Rows()`: `id`, `name`,
`source`, `settings`, `workshop`, `shared`, `info`) holds a brief of it in `info`: `name`, `vertices`,
`bones`, `rigidBodies`, `warnings`, `bounds`, whether it has a `vrm` licence or a `conversion`, and
the positions of the two bones the window frames a character by (`head`, `foot`).

| Call | Answers with |
|---|---|
| `library.Row(id)`, `library.Rows()` | the row, all rows; nothing may write into a brief |
| `library.Manifest(id)` | the whole manifest from disk; the last four are kept. A licence is always read here |
| `library.Materials(id)` | the manifest's materials, read alone; kept for the 64 characters asked for last |
| `library.Relist()` | nothing; lists every character again. The package calls this one |
| `library.Refresh()`, `library.entries` | the table of older versions, every manifest whole. For other add-ons: the first read decodes and keeps all of them |

Nothing in the package may read `library.entries` or call `library.Refresh`
([test](../../../../../tools/tests/test_hotloader_library_briefs.py.md)).

The briefs are written to `data/mmd_hotloader/library_index.json` when a map's start has listed the
library and when the map ends, never in between, so a map's start decodes only the manifests that are new. The file is a cache: a
row counts only while the manifest has the size and time it was made from and every field has its
type, and a missing or damaged file means that every manifest is read. It is written beside its
place, read back and then renamed, so a write that a full disk cuts short never becomes the index.
Hidden and deleted characters stay in it until their folder goes. A completed deletion also clears
the cached native description text for that asset.

Loaded by the client autorun; no standalone exit code. Reads local library data and ConVars; updates the client
library UI/cache and sends requested model actions. It does not publish player-wide defaults as userinfo.
