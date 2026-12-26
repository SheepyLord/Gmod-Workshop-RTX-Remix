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

The 1.1.1 review kept 1.0.4, 1.0.5 and 1.1.0 on the list. The retry in the helper runs after approval,
outside the module's consent-only build. The shared version check opens long paths and reports an
error if the open fails. The expected size, hash and version still come from the signed record.
The approval files and update journal keep the same format.

```powershell
cd tools; python -m unittest tests.test_loader_update_notice
```

Exit 0 when all pass. Reads files only.

`offer111` checks all four news lines, the new title and the install choice for a
player on 1.1.0 with automatic installs off. A previous decline stays specific to
that version. Declining 1.1.1 prevents its notice and approval.
