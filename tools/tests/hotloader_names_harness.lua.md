# hotloader_names_harness.lua

The LuaJIT harness of [`test_hotloader_names.py`](test_hotloader_names.py.md) (GitHub issue 26,
[ADR 0373](../../docs/decisions/0373-a-translated-model-name-keeps-its-original-beside-it.md)). It runs the Model
Hotloader's shipped `lua/mmdhl/names.lua` in the client realm: convars for a player who reads Simplified Chinese and
has seen the translation notice, a stand-in disk whose `mmd_hotloader/translations/zh-CN.json` caches
`Iansan -> 岩石` and a name kept as authored, `mmdhl.L` formatting with the English catalog's `mmdhl.names.both`, and
an `HTTP` stand-in that only counts requests (nothing is sent anywhere).

```powershell
luajit tools\tests\hotloader_names_harness.lua packages\model-hotloader\mmd_hotloader label
```

| Scenario | Checks |
|---|---|
| `label` | A Workshop package's model with a cached translation: `EntryName` gives `岩石`, `Iansan`; `EntryLabel` gives `岩石 (Iansan)` and the original; `Both` the same text |
| `untranslated` | A name kept as authored, and one still waiting for its translation: the name alone, no original |
| `english` | An English reader: an ASCII name shows alone and no request is made |
| `terms` | English names in per-model files are read once, only for eligible non-ASCII rows. Language changes and consent still take effect |
| `renamed` | A name the player typed stays as typed |

**Arguments:** the `mmd_hotloader` folder (it reads `lua/mmdhl/names.lua` and
`resource/localization/en/mmdhl.properties`) and a scenario. **Output:** `PASS <scenario>`; an error and a non-zero
exit otherwise. **Writes:** nothing.
