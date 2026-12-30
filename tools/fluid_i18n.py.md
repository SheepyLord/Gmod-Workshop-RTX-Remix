# fluid_i18n.py

The words of the page "Fire, smoke and blood" ([`menu.lua`](../fluid/addon/lua/nlfluid/menu.lua.md)) in six languages, in MIT catalogs of their own
([`fluid/i18n`](../fluid/i18n/README.md)). It is [`glass_i18n.py`](glass_i18n.py.md) with other folders, and works the same way.

```powershell
python tools/fluid_i18n.py update   # reads L("...") and N("...") out of fluid/addon/lua into fluid.pot and every <language>.po
python tools/fluid_i18n.py check    # refuses missing, blank, fuzzy and untranslated texts and changed printf conversions
python tools/fluid_i18n.py build    # writes fluid/addon/lua/nlfluid/i18n_data.lua
```

Commit the catalogs and the generated Lua together; `tools/tests/test_fluid_addon.py` compares them. No network, no game. Exit 0 succeeds, 1 says what is wrong
with a catalog or a file.
