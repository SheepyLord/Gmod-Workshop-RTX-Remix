# 0355: The field-build server view remains diagnostic

- **Status:** Rejected for field deployment after the 2026-12-06 copied-build gate.
- **Scope:** The test-only package client module and embedded Lua view in the existing CLIENT interface. No loader bootstrap, field install or Workshop change.
- **Relation:** Follows the failed view of [ADR 0354](0354-same-state-view-breaks-server-hook-libraries.md). Accepted ADRs 0052, 0246 and 0336 are not superseded by this rejected prototype.
- **Decision:** Keep the current same-interface view in the PoC. Do not deploy its GMA or claim server invisibility from selected clean probes.

## Evidence

An exact-hash observer on a byte-verified copy of the field game's depot build identified server datatable files and inbound `LuaCmd` calls through different `lua_shared.dll` return addresses. The first copied-build filter broke Sandbox hints and DLib's player method. A live gamemode lookup and metatable write-through repaired those callbacks; a later copied-build run had zero Lua errors with stock Nova Defender and the Workshop DLib fixture. Earlier PoC runs exercised ULib separately.

A delayed server-origin include at a root `lua/includes/modules` path then proved that a path-prefix interceptor was incomplete: the native trace labeled the file `server_file`, yet it ran in the real view and read `NativeLoaderDXLevel`. Broadening interception to non-stock server files hid that value in the same fixture. Three shader-capability probes also differed from the loader-off control until their diagnostic view answers were aligned. The final selected run exited normally with zero Lua errors and Nova authenticated. The comparison is bounded to this server, map, game build and probes; the loader-off control retained deployed files.

The source still needs environment flags, publishes a diagnostic origin marker, trusts local file bytes rather than an authenticated stock-file list, and does not disconnect before an unsupported path returns data. It has no proof for arbitrary server Lua, every enhancement, subscribed Workshop metadata, pixels or timing. The Release gate cannot pass while experimental files lack README entries and the packaged binary is still pinned to different source. [The report](../handover/server-invisible-report.md#field-build-same-interface-filter-gate-2026-12-06) gives the numbers and `out/server-invisible/provenance/` evidence.

## Next gate

A release candidate must remove diagnostic surfaces, bind all raw stock-file exceptions to verified bytes, classify every server-delivered entry or disconnect before it runs, and show that DLib, ULib, Nova, host features and package hooks still work. It then needs the full Release gate, a matched multiplayer comparison and a backup before the user-authorized field deployment. Any residual renderer or protocol observation must be stated instead of calling the package universally invisible.
