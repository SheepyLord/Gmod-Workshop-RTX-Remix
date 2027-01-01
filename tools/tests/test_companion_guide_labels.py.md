# test_companion_guide_labels.py

The guide checks all three spawn states, Face Poser and its resume button. It checks the Character
submenus, including the distinct labels for Wake, Bring to life, Stand up and Put down. A separate
fallback label keeps the balance controller available when Life is disabled.

The in-game guide tells people what to click. This test holds those words to the add-ons' own: for the page **Things to try** (`try`),
the sections Remix settings and Water and glass of the tab's page, the sections about importing, spawning, Life and Feelings, falling and getting up, and falls and bullet holes of
Characters, and the questions about them in Troubleshooting ([`guide_pages.lua`](../../companion/nativeloader/lua/nativeloader/guide_pages.lua.md),
read with LuaJIT).

- **Every label stands in the add-ons' texts:** the companion's catalogs, those of the bundled add-ons (RTX Water), of the glass, of fire and smoke, and the
  Model Hotloader's phrases, in all six languages. A label with a hint behind it ("Debris lifetime (s; 0 = until cleanup)") may be named
  without the hint.
- **The guide names no label this list does not know:** a capital letter within a sentence is a label of the list, a name (Linlong,
  Glass Rewrite) or a key. Who writes a new label into these texts adds it to the list, and the first test then looks for it.
- **A legend names the control beside its number:** where a picture's legend begins with some words and a colon ("Clear RTX
  overrides: ..."), these words have a label in them, or are one of the few descriptions written down in the test.
- **Every path is made of labels:** each step of `A > B > C`; a comma within a label does not end the path.
- **Each translation calls a label what its page calls it:** a text that names *Life and Feelings* has the Model Hotloader's own word for
  it in that language. Capital letters do not count: a sentence may begin with one.

The game's own words (its Weapons and Entities tabs, the Camera, the NPCs menu) are written down in the test, from the game's
`resource/localization`, because its files are not in this repository.

```powershell
python -E -s tools/tests/test_companion_guide_labels.py
```

Reads only; skipped without LuaJIT. Exit 0 when every test passes.
