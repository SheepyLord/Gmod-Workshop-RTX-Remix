# test_runtime_old_client_materials.py

Checks runtime patch 0147 ([ADR 0445](../../docs/decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md)):
the runtime reads an API client's opaque and translucent material extensions at the size the client's version wrote,
through copies, again. The upstream merge of 2026-12-17 (patch 0140) kept the fork's version flags but read every
field, so a 0.1000.1 client's extensions, every API client's of the RTX package, were read past their end.

- `test_reads_through_copies` reads patch 0147's hunks of `rtx_remix_api.cpp`: the unused `hasTextureTransform` and
  `hasDlssControlMask` flags and the direct `pnext::find` reads go, the copies through `clientOpaqueMaterial` and
  `clientTranslucentMaterial` and the header's `#include` come.
- `test_no_later_patch_drops_the_copies` reads the whole series: every copy line is still live and the flags are
  gone. A later upstream merge that drops the copies, as patch 0140 dropped the flags' use, fails here.
- `test_version_rules_and_defaults` rebuilds `rtx_fork_api_material_versions.h` from the patches: the fork's line
  (0.1000.1 for the DLSS control mask, 0.1000.2 for the texture transform) and upstream's (0.6.5, 0.6.6), the three
  sizes the opaque copy takes in order, the DLSS control mask on at full strength for a client without it, zeroed
  texture transforms, and the static asserts that fail the build when a field is appended after the texture transform.
- `test_the_forks_unit_test` reads the fork's `tests/rtx/unit/test_fork_api_material_versions.cpp` and its Meson
  registration: the version rules, the copies' values and clients whose extensions end at an unreadable page. That
  test includes `remix_c.h`, which the fork's base tree holds and the patches do not, so it runs in the runtime's own
  build (`meson test`), not here.
- `test_the_forks_records` checks the fork's API changelog entry and its `docs/fork-touchpoints.md` section.

From `tools`, run `python -m unittest tests.test_runtime_old_client_materials`. It reads `runtime/patches` only and
runs on every platform. Exit 0 means all checks passed. [Patch reader](runtime_patch_text.py.md)
