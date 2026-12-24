# hotloader_library_briefs_harness.lua

The LuaJIT side of [test_hotloader_library_briefs.py](test_hotloader_library_briefs.py.md) (ADR 0514). Loads the shipped
`mmdhl/library.lua` whole in the client realm, once for each start of the game a scenario makes, on a disk of JSON text
(twelve characters, two with settings, one VRM avatar, one converted model) with a small JSON reader and writer. Each
decode of a manifest is counted, and the list is compared with what the files say.

```powershell
luajit tools\tests\hotloader_library_briefs_harness.lua packages\model-hotloader\mmd_hotloader\lua\mmdhl <scenario>
```

Scenarios:

- `restart`: the index is written with a map start's listing and at a shutdown, never in between; the next start decodes
  nothing and lists the same; the natives' clean-up runs only when the last session left something to delete; a manifest of another size, one written again, a new one and one that is gone are the only ones read.
- `damaged`: an index that is missing, empty, not JSON, of another version or shape, cut at 24 places, with other sizes,
  times, ids or types gives the same list as no index, and is made again; the same for the row of a deleted character,
  which has settings alone.
- `written`: a write cut short by a full disk never replaces the index and leaves no staged file.
- `whole`: `library.entries` and `library.Refresh()` answer with the old table: plain tables with every manifest whole,
  the same keys to iterate, current after rebuilds, additions and changed settings.
- `manifest`: `library.Manifest` equals the file, keeps the last four, follows a file written again or removed.
- `materials`: `library.Materials` equals the manifest's materials in every layout, also beside nested keys of the same
  name, and reads nothing while the manifest stays.
- `planted`: an index that lies changes what the list shows, not a licence or a manifest.
- `on_demand`: loading the file reads nothing; the list comes a tick later, or whole and once when something asks earlier,
  whichever function it asks with.
- `one_table`: `library.Rows()` is the same table after listings, installs and a listing read in slices; the old content
  shows until the last slice, and the growing list hangs on an upvalue from its first row.
- `settings`: later starts open no settings file and list the same, deleted characters stay away; a file changed while the
  game was closed is the only one read; two writes within one second at one length both show, and such a text is not in the
  index until the file has been left alone for three seconds; nonsense in the index is not believed.
- `odd`: manifests no importer writes (fields of other types, a file that is no JSON) leave every other row as it was.

In every scenario but `whole` and `on_demand` the package itself must leave `library.entries` unread. Prints `PASS <scenario>` and exits
0; otherwise a Lua error names the failed check (exit 1). Writes nothing.
