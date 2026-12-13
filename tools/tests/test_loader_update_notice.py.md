# test_loader_update_notice.py

Tests of automatic loader updates ([ADR 0394](../../docs/decisions/0394-loader-updates-install-by-default.md)):

- **The notice in the menu realm**: runs [loader_update_notice_harness.lua](loader_update_notice_harness.lua.md) under
  LuaJIT for each scenario (skipped when LuaJIT is not installed).
- **Its text**: every `N"..."` string of `loader_update.lua` has a translation in the six `companion/i18n/<language>.po`;
  each release's What's new has one to four lines of at most 160 characters.
- **The update code the RTX client module carries**: the SHA-256 of the loader's update code
  (`loader/proxy/update.cpp`, `update_package.*`, `update_image.cpp`, `update.h`, `loader/core/src/update_files.cpp`,
  `loader_update.cpp` and their headers, line endings normalised) equals `UPDATE_CODE_DIGEST`. The module records a
  consent with this code for the loaders in `kKnownLoaders` (`loader/client/update_consent.h`), whose own helpers must
  honour it. When the code changes, the test fails until someone checks that a consent is still what those loaders
  honour, closes or extends the list, and records the new digest.

```powershell
cd tools; python -m unittest tests.test_loader_update_notice
```

Exit 0 when all pass. Reads files only.
