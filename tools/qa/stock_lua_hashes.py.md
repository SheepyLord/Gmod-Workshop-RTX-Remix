# Stock client Lua hash generator

Builds `loader/client/stock_lua_data.h` from the existing x86-64 PoC and a
byte-verified copy of the field depot build. The field Lua files are checked
against their cached depot manifest before their SHA-256 values are emitted.
The earlier PoC build's cached manifest is no longer present; its source copy
was previously verified against that build's depot manifests. Generated output
contains only relative Lua paths and digests, no game source or local paths.

Run with `--poc-root <PoC install> --field-root <field-build copy>
--field-manifest <depot 4001 manifest> --out loader/client/stock_lua_data.h`.
Pass `--check` to verify an existing header without changing it.
