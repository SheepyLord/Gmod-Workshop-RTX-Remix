# 0445. Old API clients' material extensions read at their own size

- **Status** Accepted 2026-12-21. The user's request of 2026-12-21, item 2 of the four they picked from the
  "Unshipped work" tracker: "Runtime: old API clients' material checks (patch 0140)".
- **Scope** Runtime patch 0147. Package only, no loader change.
- **Report** [old-client-materials-report.md](../handover/old-client-materials-report.md).

## Context

- The Remix API's material extensions grow at their ends. On the fork's API line, 0.1000.1 appended the DLSS control
  mask to `remixapi_MaterialInfoOpaqueEXT` (upstream 0.6.5) and 0.1000.2 the texture transform to it and to
  `remixapi_MaterialInfoTranslucentEXT` (upstream 0.6.6). The fork's API changelog promises that the runtime reads
  the new fields only from clients that report those versions, so older binaries keep working unchanged.
- A client allocates and writes only what its version knows. Measured with the runtime's header: the opaque
  extension is 160 bytes, of which a 0.1000.1 client writes 128 and a 0.1000.0 client 112; the translucent extension
  is 88 bytes, of which a 0.1000.1 client writes 56.
- The upstream merge of 2026-12-17 (runtime patch 0140, [ADR 0420](0420-the-runtime-merges-upstream-main-of-2026-12-17.md))
  took upstream's `toRtMaterialWithoutTexturePreload`, which reads every field, and kept the fork's two version flags
  without using them. Upstream's own gates (0.6.5, 0.6.6) cannot serve the fork's line: every 0.1000.x version
  compares above them.
- Every API client of the RTX package is built against the fixes' 0.1000.1 header: RTX Water's native core, the RTX
  fixes' client module (its Lua material bindings, used by the Advanced Material Editor's RTX bridge and Seamless
  Portals) and the debug module. So since 2026-12-17 the runtime has read 32 bytes past each of their opaque and
  translucent extensions. In RTX Water's material job those bytes are its own `MaterialInfo`, which came out as a
  texture scale near 7.2e22 and an offset near 2.7e11; its water ignores a material's texture transform, so nothing
  showed ([RESEARCH.md](../RESEARCH.md), the poolrooms round). Where an extension ends at the end of readable
  memory, the read faults.

## Decision

1. **A fork-owned header**, `rtx_fork_api_material_versions.h`, holds the rules:
   - `clientHasDlssControlMask` and `clientHasTextureTransform` decide by the client's version: 0.1000.1 and 0.1000.2
     on the fork's line, and upstream's 0.6.5 and 0.6.6 for any other minor.
   - `clientOpaqueMaterial` and `clientTranslucentMaterial` copy only the bytes the client's version wrote. The rest
     is zeroed, which means no texture transform (`textureScale_hasvalue` false, so a scale of 1). A client before the
     DLSS control mask gets it on at full strength, the values this runtime and upstream's bridge gave such clients
     before the merge.
2. **`toRtMaterialWithoutTexturePreload` reads both extensions through those copies.** This is an inline tweak of
   about eight lines in the upstream file, recorded in the fork's `docs/fork-touchpoints.md` as its rules ask. The
   unused flags are gone.
3. **Guards against the next growth and the next merge:**
   - static asserts fail the runtime's build when a field is appended after the texture transform, so that field
     needs its own rule;
   - this repository's gate test fails when a later patch drops the copies;
   - the fork's unit test reads clients whose extensions end at an unreadable page.
4. The version compared is still `s_apiVersion`, which belongs to the last client to initialise. Every client of the
   package is 0.1000.1.

## Alternatives

- **Restore the old ternaries inline.** That is fourteen changed lines in an upstream function, where the next merge
  would conflict again. The fork's rules prefer fork-owned code with a short call.
- **A version for each client.** Every client gets the same function table, so the runtime cannot tell which client
  is calling; it would need a table per client. Not needed while every client of the package is 0.1000.1.
- **Read at the oldest initialised client's version.** This is safe when versions are mixed, but it drops a newer
  client's fields while an old one is loaded. Nothing in the package needs it yet.

## Consequences

- 0.1000.0 and 0.1000.1 clients' materials are read as they were written:
  - RTX Water's water material gets no texture transform, where it had a garbage one that its instances ignored;
  - the fixes' Lua materials get no texture transform, where they had whatever followed their structs in memory.
- 0.1000.2 and newer clients are read as before.
- The bridge's client lost its own copies of these rules in the same merge. The package does not use the bridge, so it
  is left as upstream has it.
