# Translations of the page "Fire, smoke and blood" (MIT)

`fluid.pot` is the English, taken from `L("...")` and `N("...")` in [`fluid/addon/lua`](../README.md); the six `.po` files are zh-CN, zh-TW, ja, ko, fr and ru. They
were written for this project and await a native reader. They hold nothing of the GPL catalogs of the companion's bundled interfaces.

Edit `msgstr` in UTF-8 and keep `%d` and `%.1f` as they are. The page follows `nativeloader_language`, else `gmod_language`, else it is English.

```powershell
python tools/fluid_i18n.py update   # after a change of the English
python tools/fluid_i18n.py check
python tools/fluid_i18n.py build    # writes addon/lua/nlfluid/i18n_data.lua; commit both
```

"Simulated fire and smoke", the page's name and the line beside the large switch stand on the companion's page
[New effects](../../companion/nativeloader/lua/autorun/client/nativeloader_effects.lua.md) too, from these catalogs.
