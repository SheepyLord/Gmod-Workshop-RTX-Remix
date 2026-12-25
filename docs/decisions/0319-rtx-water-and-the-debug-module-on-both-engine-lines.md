# 0319. RTX Water and the debug module on both engine lines

**Status** Accepted, 2026-12-02. Decision 3, "Each append validates the live list before taking any jobs", is amended by [ADR 0543](0543-rtx-waters-core-the-same-waves-for-less.md) (2026-12-24). After the first port the user wrote, “Not ported: RTX Water's native core and the debug module stay off on the default/dev engine; Water draws its Lua meshes there. Also delegate CodeX to port it.” This is package work under the same day's instruction, “With Codex, please built all items recorded in the loader-next-designs.md”. Supersedes decision 7 of [ADR 0309](0309-the-packages-native-modules-on-both-engine-lines.md) (Water and the debug module off on the default, prerelease and dev branches' engine until ported).

## Context

The fixes client has two builds because the game's two SDKs give different meanings to virtual calls. Water used a material-system slot before checking the render queue. RTXDebug imported a tier0 symbol that the public and dev games lack. Windows resolves static imports before a module gets a chance to return a Lua error. The first port therefore limited both optional modules to sessions where the X fixes client opened. [ADR 0309](0309-the-packages-native-modules-on-both-engine-lines.md)

## Decision

1. Build Version 4 Water and RTXDebug 0.2.2 once per SDK from shared source. Keep the two X filenames. Add `gmcl_rtxwaterMain_win64.dll` and `gmcl_rtxdebugMain_win64.dll` as ordinary schema-1 `lua-binary-module` files under `garrysmod/lua/bin` with `replace-owned` policy. Debug's pair follows the existing debug inclusion switch. Each build records its source tree, helper, SDK, toolchain and generated import libraries. [Builder](../../tools/ci/build_modules.ps1.md)
2. Compile the same open check into all four DLLs. The SDK's cvar version selects the line. Before initialization the module asks the loaded factories for that cvar version and VMaterialSystem080, then checks 151 or 147 callable entries followed by a non-callable boundary. The live table must reside in the materialsystem image. A refusal starts with `rtxwater: engine line mismatch` or `rtxdebug: engine line mismatch`.
3. Water verifies GetRenderContext at slot 102 or 98 and recognizes both slot-145 context getters before using the queue. The active queued context's methods must reach the checked appender and runner. Each append validates the live list before taking any jobs. Texture paths use the installed module's game root. Meshes continue through the Remix API. A missing binary or refused layout leaves the Lua surfaces and ripples available. [Water ABI and source record](../../packages/fixes/licenses/oversized-skinning/rtxwater/engine-lines/README.md)
4. RTXDebug resolves CommandLine on X and CommandLine_Tier0 on classic from the already loaded tier0. Its SDK supplies the matching FindParm slot. Classic obtains console flags through IsFlagSet. The local-session, game-thread, launch-flag and cheats conditions and the renderer restore route retain their original policy. [Debug ABI and source record](../../packages/fixes/licenses/rtxdebug/engine-lines/README.md) · [ADR 0237](0237-developers-set-remix-options-through-the-debug-modules-developer-gate.md)
5. Keep the selector in the fixes client autorun. The verified initializer can skip a fixes owner already delivered by a multiplayer server. The Water-owned compatibility include accepts that previous autorun's affirmative X handoff. The new autorun retains the X handoff for old adapters. Only a successful fixes open publishes the helper for those two names. Each caller uses the BASE_PATH layout hint. Only the first module's own mismatch permits a second attempt. Other failures retain their original error. Water's rendering boundary logs a require error once and continues on Lua.
6. The broader loader designs require no change for this port. It needs no new capability, loader binary, manifest field or workflow trigger. The material editor bridge locates the game by walking up from the executable until it finds the game and Remix directories, and uses the shared Lua ABI. [Round designs](../handover/loader-next-designs.md)

## Consequences

Both X binaries have changed machine code because both now validate the live engine at open. Water also validates the context getter and resolves its root from its module. Debug's lookup allows even the wrong DLL to reach its refusal on either engine. The upstream source and dependency commits and the old module roots are preserved. The source bundles record hashes of the old packaged code, the control build using the previous recipe, and each delivered image. [Water build identities](../../packages/fixes/licenses/oversized-skinning/rtxwater/engine-lines/builds.json) · [Debug build identities](../../packages/fixes/licenses/rtxdebug/engine-lines/builds.json)

The linked DLLs passed the synthetic engine opens, including wrong registrations, wrong lengths and a copied table. The PE audit checked imports and the Water layouts against the public, dev and both X snapshots. The released 0.16.0 reader accepted the revised fixes manifest and the combined 2,407-file review manifest. All four deployed payload hashes matched the selected delivery. The four DLLs and the ten text files were imported and indexed at integration; the game sessions are pending. [Regression tests](../../tools/tests/test_optional_engine_lines.py.md)

## Independent review, 2026-12-02

After the review the lead asked for fixes 1, 2, 4 through 10 and 15 through 18 and for the limits below to be
recorded. Water parses raw
Lua arrays before locking, checks conversions and budgets the surface, then commits the prepared geometry,
simulation and renderer resources together. A refusal preserves the previous surface. Queued jobs stay with
Water until the verified list accepts them. Cleanup retries after fallback, including across map changes.
Repeated opens preserve the owner's state and a foreign close leaves it alone.

Engine.World reads the installation path only when the native local developer gate succeeds. Hook source
locations follow the same rule. Diagnostic strings, snapshots, forwarded renderer results and captured command
text filter host paths and account identifiers. Native close restores the classic override through its Main
owner. The official debug client checks both executable layouts, the selected window PID and the installation
root. Its request and reply stay bound to that process.

The linked regressions extend the existing GPL fixture. The MIT-side host was removed. The test calls the
real Status, World, SetConfig, native close and Water callbacks with synthetic services. A neighboring command
method is a negative control. The four-image audit traces both actual body transform producers. The build note
names the supported builder. Live sessions remain pending.

### Known limitations and follow-up

- **3. Texture containment.** An installation subdirectory can be a junction. A lexically relative name can
  resolve outside the installation when the renderer later opens it. Strong containment requires validation
  at the eventual open or a restricted set of texture identities.
- **11. Debug file transport.** The request size check follows the file read and the reply limit follows
  construction/serialization. A refused result write can still produce DONE and a successful dispatcher return.
- **12. Loader-lock lifetime.** Water now creates its simulation after the guarded open and debug explicitly
  borrows the loaded cvar provider, which the linked close-and-release test verifies. The CPU-feature probe,
  other inherited CRT globals and outstanding retirement storage still have process attach/detach lifetimes.
- **13. Rebuild identity.** The pinned recipe identifies the inputs and the SHA-256 identifies one delivery.
  Independent clean links of this revision matched sizes and complete runtime-function tables but differed
  at 1,039/1,203 code bytes for X/classic Water and 128/341 for X/classic debug.
- **14. Interrupted collection.** Copying DLLs before the shared record is finalized can leave mismatched
  outputs, and truncated prior JSON can stop a subsequent build. Use a fresh output directory pending
  transactional publication and locking.

## Alternatives considered

A renamed X DLL would enter the wrong material slot or fail during Windows import resolution. A separate source fork would add a second maintenance path for the render queue and the developer gate. A manifest selector or a loader version check would introduce a dependency on a loader release. The paired builds use the existing package and Lua entry points.

