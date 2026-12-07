# 0373. A translated model name keeps its original beside it

- Status: Accepted 2026-12-07, for GitHub issue 26 ("Workshop Distributed Model Hotloader Addons Have Confusing
  Translation in non English Languages"), the user's own issue with its proposal: "the original name supplied by the
  package (Usually English) to always be displayed next to the translated name".

## Context

The Model Hotloader shows names that come from model files in the player's language (`lua/mmdhl/names.lua`): a
player who does not read English gets Google Translate's version of a Workshop package's model names, of
server-shared models' names and of imported models whose name was not changed. A character's name is a proper noun
that machine translation handles badly. The issue's screenshot (Simplified Chinese, the Wuthering Waves packs): "岩石",
"我知道", "秘密" — words for rock, "I know", "secret" — in the library's list in place of the characters' names. The
original name was only in the row's tooltip.

## Decision

1. `names.EntryLabel(kind, entry)` gives a library entry's name as `<translation> (<original>)` whenever a
   translation is shown, in each language's own `names.both` format (full-width brackets in Chinese and Japanese);
   otherwise the name alone. `names.EntryName` keeps its two return values for code that needs them apart.
2. Every place where the name stands for the model uses it: the library window's rows, its name header and status
   line, the scene list, the bodygroup, entity, physics and prop editors' titles, the Workshop export list and the
   Static Prop tool's list. The NPC spawn list and the spawn icons' placeholder labels use `names.Both`, the same
   format.
3. Names typed by the player (renames, prop presets) stay as typed; an English reader's ASCII names are never sent
   for translation; a name kept as authored or still waiting for its translation shows alone. Translation itself and
   its switch (`mmdhl_translate_names`) are unchanged.

## Consequences

- A wrong translation can no longer hide which character a row is; search already matched the original.
- Rows are longer in other languages; sorting follows the translation, as before.
- Not done: a package giving its own names per language (official character names in Chinese, for example). The
  manifest has no field for it; that would be a change to the content-pack format and the Hotloader's import.
- Test: `tools/tests/test_hotloader_names.py` with `hotloader_names_harness.lua` (the shipped `names.lua` with a
  cached translation), which fails on the earlier `names.lua` (no `EntryLabel`), and source checks of the call
  sites.
