# 0420. The runtime merges upstream dxvk-remix main of 2026-12-17

Date: 2026-12-17. Status: accepted (the user's request of 2026-12-17, relayed by the coordinating session: "catch the
runtime up with NVIDIA's dxvk-remix").

## Context

[ADR 0218](0218-the-runtime-follows-upstream-dxvk-remix-main.md) set the procedure: each update of NVIDIA's
`dxvk-remix` `main` is one squashed patch on top of the series, merged with the last merged upstream commit as its base.
[ADR 0265](0265-the-runtime-merges-upstream-main-of-2026-11-23.md) brought `58ac72412` (2026-11-23, patch 0106). By
2026-12-17 `main` had moved 92 commits (167 with merges) to `17d630c1e`, 411 files: large VRAM and BLAS work, a new
texture streaming policy, two use-after-free fixes, map-load and exit fixes, motion vectors in translated world space,
PSR, POM, SHaRC and frame generation fixes, importance-driven sparse rendering (off by default), a sky compositor for
Remix API sky layers, Remix API 0.6.14 to 0.7.4 with breaking changes, a new USD library and RTX IO 0.6.39557084.
62 files conflicted (170 hunks); 96 more were changed by both sides and merged by git.

## Decision

1. **Patch 0140 is upstream's `58ac72412..17d630c1e`**, merged onto patches 0001-0139 with `58ac72412` as the base (a
   temporary `git replace --graft` of 0106's squashed commit `51dde2c63` onto it) and squashed into one commit on the
   fork clone's branch `claude/upstream-main-1217`. `base.json`'s fork commit and patches 0001-0139 stay as they are. The
   next update merges `17d630c1e..<main>` the same way.
2. **The fork's Remix API line stays compatible: 0.1000.4.** Upstream's eleven new functions follow `UpdateMaterial`,
   except its `DestroyTexture`, which is the fork's slot (it now also releases upstream's texture handles), so the
   interface has 57 functions; upstream's struct types 34-36 are 35-37 here. **Upstream 0.7's breaking changes are not
   taken on the fork's line**, because the package's modules (the RTX fixes, RTX Water, ToPBR) are built against
   0.1000.1-0.1000.3 and pass file paths: material and dome light textures stay paths, where `"0x<hex>"` now also names
   an upstream texture handle (and the C++ wrapper's setters accept a handle as that path), and `CreateMesh` keeps the
   caller's hash as the handle unless `rtx.gpuResidentScene` is on. The fields upstream added to existing structs are
   read only from 0.1000.4 clients: an older client's surfaces are read at their 88-byte size without flags, its dome
   lights get opacity 1 and alpha blending.
3. **API dome lights go through upstream's sky compositor.** Upstream removed the dome light's shader arguments and draws
   API domes and meshes of the Sky category into the sky matte and probe; the fork's shaders, the Enhanced sky (NUMOS)
   and the composite now give way to `RaytraceArgs::skyHostOverride` as they gave way to the dome. The fork's
   persistent and batched domes (`CreateLightBatched`, which the RTX fixes' `RemixLight.CreateDome` uses) are fed to
   the compositor every frame, so an add-on's dome light still replaces the sky and lights the scene. A dome without a
   texture draws nothing into the sky, as before: the fork's dome arguments were active only with a texture, and
   upstream's compositor skips such a dome.
4. **Where both sides took the same resource, the fork keeps its place and upstream moves**, as in ADR 0218: composite,
   GBuffer, active pixel mask, sparse pass and debug view bindings, two surface flags (to `flags0` bits 6 and 7), and
   the `AlphaState` layout (14 bytes with an explicit pad).
5. **Upstream's behaviour where it fixes a fault, the fork's structure where the fork had one:**
   - `SetConfigVariable` takes upstream's write path (writes before `Startup` kept, never-saved options to Derived
     Settings, the API write mutex around option resolution and the menus); an empty value still changes nothing and
     succeeds (patch 0104);
   - a config file keeps the fork's `loaded` flag (a missing file is an empty configuration, an unreadable one blocks
     saving) beside upstream's `fileRead`;
   - BLAS routing is upstream's `requestsOwnBlas` with 0124's repeated-mesh sharing inside it; 0133's merged-BLAS reuse
     keeps its bucket key with upstream's "changing" rule; 0010's combined flags give way to upstream's per-flag BLASes;
   - textures follow upstream's streaming policy (REMIX-6559) with 0025/0026/0030's give-way, restore and first-draw
     rules inside it; 0026's second subtraction of pinned bytes is dropped;
   - diagnostics stay declined by default (patch 0009) with upstream's held-report flow.
6. **The package ships upstream's new runtime files**: RTX IO 0.6.39557084's `rtxio.dll` (and every USD resource the new
   library changed) with the new `d3d9.dll`.
7. **The Remix menu's new texts are translated** into the six languages as runtime patch 0141, as patch 0100 followed
   0093.

## Consequences

- RTX Remix's fixes and VRAM work of the last three weeks reach players; the BLAS changes cut VRAM where replacement
  meshes repeat and where large static meshes are compacted.
- Upstream's `rtx.texturemanager.limitBudgetByGpuMemory` (on) caps the texture budget by the GPU's memory: 1 GiB on an
  8 GB card, 6 GiB on 24 GB. Replacement textures may stream at lower detail on small cards; the option can be turned off.
  The user chose NVIDIA's default on 2026-12-17, after first asking for twice the cap: "Nevermind about my adjustment
  of the cap, keep them at NVIDIA's default instead." The package keeps the option on with NVIDIA's tiers.
- An API dome light is scaled by `rtx.skyBrightness`; by a reading of the fork's shaders, a textured dome in sky modes 0
  and 1 is drawn once where the fork drew it twice (not measured in the PoC).
- The sky behind additive particles is no longer darkened (upstream 90ede8a5c, carried into the fork's sky paths).
- Remix API clients built against 0.1000.4 can use upstream's texture, config layer, retained light and resolved option
  functions; the package's own modules do not need a rebuild.
- The 32-bit bridge is not built by this project and was not adapted to the fork's 0.1000.4 line.
