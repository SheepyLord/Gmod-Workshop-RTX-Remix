# test_companion_guide_labels.py

The guide checks all three spawn states, Face Poser and its resume button. The Life and Feelings submenu and the separate command for standing up use different localization keys for the same English label.

The in-game guide tells people what to click. This test holds those words to the add-ons' own: for the page **Things to try** (`try`),
the section Water and glass of the tab's page, the sections about importing, spawning, Life and Feelings, falling and getting up, and falls and bullet holes of
Characters, and the questions about them in Troubleshooting ([`guide_pages.lua`](../../companion/nativeloader/lua/nativeloader/guide_pages.lua.md),
read with LuaJIT).

- **Every label stands in the add-ons' texts:** the companion's catalogs, those of the bundled add-ons (RTX Water), of the glass, and the
  Model Hotloader's phrases, in all six languages. A label with a hint behind it ("Debris lifetime (s; 0 = until cleanup)") may be named
  without the hint.
- **The guide names no label this list does not know:** a capital letter within a sentence is a label of the list, a name (Linlong,
  Glass Rewrite) or a key. Who writes a new label into these texts adds it to the list, and the first test then looks for it.
- **Every path is made of labels:** each step of `A > B > C`.
- **Each translation calls a label what its page calls it:** a text that names *Life and Feelings* has the Model Hotloader's own word for
  it in that language. Capital letters do not count: a sentence may begin with one.

The game's own words (its Weapons and Entities tabs, the Camera, the NPCs menu) are written down in the test, from the game's
`resource/localization`, because its files are not in this repository.

```powershell
python -E -s tools/tests/test_companion_guide_labels.py
```

Reads only; skipped without LuaJIT. Exit 0 when every test passes.
