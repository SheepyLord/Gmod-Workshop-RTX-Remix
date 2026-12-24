# 0514. The library keeps briefs of its characters

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** The Model Hotloader's Lua and natives, the RTX fixes' imported game PBR. Package only.
- **Extends** [0238](0238-the-hotloaders-map-start-work-once-and-after-the-map-runs.md); keeps the rules of
  [0234](0234-what-a-server-a-workshop-item-and-lua-may-reach.md).

## Context

- The Model Hotloader's library kept the decoded `manifest.json` of every installed character from the map's start: some
  200 KB of Lua tables each, two thirds of them bones. The list shows a name and a number of vertices.
- 535 characters held 99 MB of the client's Lua heap; a library of 737 would hold some 140 MB. Lua's collector goes
  through all of it in each cycle.
- Every map start read and decoded all of them, 53 MB of JSON.
- A table that hides its content behind a metatable is no way out. Garry's Mod's LuaJIT ignores `__pairs` and `__len`, so
  an add-on that iterates such a table finds something else than before.

## Decision

1. **A library row holds a brief of the manifest:** name, counts, warnings, bounds, whether there is a VRM licence or a
   conversion, and the positions of the two bones the window frames a character by. Rows are plain tables in one list that
   is filled in place and never replaced.
2. **`library.Manifest(id)` reads a whole manifest when something needs one** (the parts editor, a licence) and keeps the
   last four. `library.Materials(id)` reads the materials alone, for the RTX fixes' imported game PBR. A licence is always
   read from the manifest.
3. **The briefs are kept in `data/mmd_hotloader/library_index.json`.** It is a cache and nothing more: versioned, each row
   checked against the manifest's size and time and for the type of every field, written beside its place, read back and
   renamed. A missing, damaged or lying index gives the same list, or at worst another name in it. It is written with a
   map's load and at its end, never while the player plays. Places are text with 17 digits: Garry's Mod's JSON writer is a
   unit off in the last one now and then, and would be again at each writing.
4. **The index also holds the text of each character's settings file** (name, folder, favourite, spawn choices), as it is
   in the file, with that file's size and time. 0238 read these files at every listing, because a rename can write the
   same size within the same second. That still holds: a text counts only once its file has been left alone for three
   seconds.
5. **Size and time come from the natives** in one question that does not open the file. `file.Size` opens it, and an
   antivirus looks at every file a game opens for the first time.
6. **The list is made one tick after the add-on's files have loaded**, or as soon as somebody asks for it. The clean-up of
   deleted models, which read every manifest, runs only when `cleanup.json` says that something waits.
7. **`library.entries` and `library.Refresh()` still answer other add-ons** with the plain table of whole manifests. It is
   made when somebody first reads it and then kept up to date. Nothing in the package may read it; a test checks that.

## Consequences

- With 535 characters and 467 saved carriers the client's live Lua heap after a map's start is 43 MB instead of 285,
  together with [0515](0515-saved-carriers-are-read-at-their-first-use.md) (counted in one session each, so a busy
  computer does not change it).
- All 535 rows and settings equal their files in the game, to the last digit.
- An add-on that reads `library.entries` brings the old memory back, and a pause while every manifest is decoded. None of
  some 140 add-ons looked at does.
- The first start after the update decodes everything once more, as every start did before.
- The first form of this change put a new list into a local of `library.lua` while that file was loading. Garry's Mod's
  LuaJIT can compile such a store without telling the collector, which can then free the list while it is in use
  ([0521](0521-code-compiled-while-loading-is-thrown-away-once.md)). Hence the one list, the listing after the load, and
  `tools/tests/test_lua_load_stores.py`, which holds every Lua file of the package to the rule.
