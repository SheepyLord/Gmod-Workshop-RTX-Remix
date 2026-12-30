# test_runtime_tiers.py

Checks the repository's packaged performance tiers against a pinned table of real RTX option
names, C++ types and inclusive ranges or enum values. The table cites the fully patched R6 T4
runtime snapshot, its commit, the reference-document hash, and each declaration's file and line.
Numeric bounds come from declarations, type limits, the OMM UI's nonnegative MiB range and
the sky-probe UI's six supported power-of-two extents (256 through 8192).
Refresh the table against the patched source when `runtime/base.json` changes; tests need no
runtime checkout, game, GPU or downloads.

Every `packages/runtime/layers/*.conf` is parsed. Low, medium and any newly added layer must use
the table: unknown/misspelt keys, wrong types, invalid enums and values outside the bounds fail.
Classic and compiler layers are pinned by SHA-256 instead: high stays byte-identical, and a
baseline edit fails until explicitly reviewed. That every key of every layer, the classic layer's
213 included, is an option the runtime declares is not checked here, for want of a runtime source:
[`remix_layer_options.py`](../remix_layer_options.py.md) checks it at each runtime build
([ADR 0447](../../docs/decisions/0447-classic-options-no-runtime-reads.md)), and has to be run by
hand after a layer change without one, as the failure's message says. Fixtures exercise bad
assignments, duplicate keys, incorrect types, and each numeric/enum boundary.

Run `python -m unittest tests.test_runtime_tiers -v` from `tools`, or `tools\test.ps1`.
Reads only the packaged text layers, writes nothing, and uses unittest's exit code (0 on success).

The shader profile check reverses just the two reviewed DXVK settings, takes out the two lines of
[ADR 0730](../../docs/decisions/0730-the-radiance-cache-learns-the-light-itself.md), and requires the exact prior baseline digest.
