# test_hotloader_names.py

GitHub issue 26 ([ADR 0373](../../docs/decisions/0373-a-translated-model-name-keeps-its-original-beside-it.md)): the
Model Hotloader sends model names to Google Translate for players who do not read English, and a machine
translation of a character's name can be wrong ("Iansan" came back as a word for rock). Wherever a library entry's
name stands for the model, the translation now has the name the model or its package came with beside it:
`岩石 (Iansan)`.

```powershell
python -I -m unittest discover -s tools\tests -p "test_hotloader_names.py"
```

- `NamesTests` runs [`hotloader_names_harness.lua`](hotloader_names_harness.lua.md) under LuaJIT (skipped without
  it): the shipped `names.lua` with a translation cache on a stand-in disk and the English catalog's `names.both`.
  A translated package name gives the label with its original, a name kept as authored or still waiting for its
  translation shows alone, an English reader's ASCII name shows alone and is never sent, a name the player typed
  stays as typed. The `terms` scenario counts lookups before and after language and consent changes.
- `NamesSourceTests` reads the Lua: the library window's rows, header and status (`shownName` in `ui.lua`), the
  editors' titles, the Workshop export list and the Static Prop tool's list use `names.EntryLabel`; the NPC list and
  the spawn icons' placeholder labels use `names.Both`; every catalog formats both names.

**Inputs:** `packages/model-hotloader/mmd_hotloader`. **Writes:** nothing. **Exit:** unittest's.
