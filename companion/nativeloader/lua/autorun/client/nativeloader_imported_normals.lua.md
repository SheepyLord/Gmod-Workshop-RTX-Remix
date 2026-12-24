# nativeloader_imported_normals.lua

Optional world-render normals for Model Hotloader characters and static props. The archived
ConVar nativeloader_imported_model_normals defaults off. Its switch, **Recalculate normals for RTX**, is on the RTX Remix
tab's page Rendering > Model outlines ([`nativeloader_menu.lua`](nativeloader_menu.lua.md)); until 2026-12-22 it was in
the Model Hotloader's window.
Every quarter second it gathers active material hashes, including late captures and overrides,
and writes only the runtime's additive NoSave importedModelSmoothNormalTextures option.
Startup, disabling or removing models clears stale owned tags. Authored files and saved category lists remain
unchanged. Remix generates area-weighted geometry normals; normal maps remain active. Texture
tags affect every draw sharing those captured textures, including another instance or preview.
No disk/network operations, game launch, or exit status. Missing APIs are skipped and rejected
updates are retried. GPU validation is intentionally waived for requests 17–20.

While the option is on, the Model Hotloader draws every part of a character alone (`mmdhl.native.SetMergedParts(false)`,
repeated with each scan). Remix averages normals within one draw, and in a draw made of several parts two layers that lie on
each other and face opposite ways would cancel out. Off again, `mmdhl_merged_parts` decides. Older natives have no such function
and draw every part alone anyway.

Only in this machine's RTX starts ([ADR 0206](../../../../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md)): its first line of code returns when `NativeLoaderRTXStart()`, set by `!!!!nativeloader_engine_guard.lua`, says the loader did not activate RTX (a start through an off switch, a removed loader, files a loader left behind).
