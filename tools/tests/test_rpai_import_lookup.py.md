# test_rpai_import_lookup.py

Offline unit tests of how rpai (`skills/mmd-remix-pbr`) finds the Model Hotloader import of a PMX
(`hotloader.find_asset_id`, `import_sources`): by the source path Model Hotloader recorded, in the folder outside the
game where it keeps that list since 2026-11-16 or in the cache's `sources.local.json` of before, whatever the path's
case and slashes; by the PMX's own bytes when no list names it or there is no list (rpai stopped with
`FileNotFoundError` there until 2026-12-21), the newest import winning; and a clear error when there is no import. The
last case reads the package's Model Hotloader source (`packages/model-hotloader/source`): when that list moves again,
it fails.

```powershell
Set-Location tools; python -m unittest tests.test_rpai_import_lookup -v
```

`tools\test.ps1` runs it with the other tests in `tools\tests`. Standard library only.

## Side effects

Writes only into a temporary folder under `out\tmp`, removed after each test; `MMDHL_SOURCES_DIR` points the list
there, so the player's own is never read. No game, no network.

## Exit codes

0 when every test passes, 1 otherwise (unittest's own codes).
