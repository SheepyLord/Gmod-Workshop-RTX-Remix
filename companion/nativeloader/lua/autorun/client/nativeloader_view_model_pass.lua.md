# nativeloader_view_model_pass.lua

Keeps add-ons from ending path tracing before or inside the player's view models
([ADR 0385](../../../../../docs/decisions/0385-path-tracing-through-the-view-models.md), the QoL round of 2026-12-10,
items 7 and 9). Client realm of an RTX start; nothing in a start without RTX.

The RTX runtime path traces a frame up to its first 2D draw into the screen (or a target of the screen's size) or its
first read of the screen, and rasterizes everything drawn after it ([RESEARCH](../../../../../docs/RESEARCH.md), R25). A
read or 2D draw before the view models therefore leaves the gun and hands unlit and a magnified ARC9 scope's lens black;
one between a gun and its attachments lays the attachments over the gun out of place. The RTX fixes' ARC9 patch moved
ARC9's own reads after the view models (ADR 0136); this does it for every add-on.

## What it does

From a frame's `PreRender` until its view models are drawn (`PreDrawEffects` with the screen bound, the main view; a
`render.RenderView` into a target runs those hooks too and changes nothing):

| Call | Before the view models (`world`) | While they are drawn (from `PreDrawViewModels`, `view`) |
|---|---|---|
| `render.UpdateScreenEffectTexture`, `UpdateRefractTexture`, `UpdatePowerOfTwoTexture`, `UpdateFullScreenDepthTexture`, `CopyRenderTargetToTexture`, the screen bound | made after the view models, in order (at most 64 a frame; more are made at once) | the same |
| `render.DrawScreenQuad`, `DrawScreenQuadEx`, `DrawTextureToScreen`, `DrawTextureToScreenRect`, and `surface`'s draws inside `cam.Start2D`, into the screen or a target of its size | drawn, named | left out, named |

A moved `UpdatePowerOfTwoTexture` answers `render.GetPowerOfTwoTexture()`. `surface`'s draws outside `cam.Start2D`
(`cam.Start3D2D` text and panels in the world) are perspective draws the runtime path traces and are left alone. Reads
and draws into any other target, and everything after the view models, are unchanged. Should a frame have no `PreDrawEffects` with the screen
bound, the window ends at `RenderScreenspaceEffects` or `PreDrawHUD`, before post-processing and the HUD; a read
left over is made at `PostRender`.

The window's steps (`PreRender`, `PreDrawViewModels`, `PreDrawEffects`, `RenderScreenspaceEffects`, `PreDrawHUD`,
`PostRender`) run first where the render
guard dispatches those events (`NativeLoaderRenderGuard.BeforeEvent`), before every add-on's callback of them, so an
add-on's own `PreDrawEffects` callback finds the window closed whatever the order of the callbacks; the same steps as
hooks are the fallback where a hook library (DLib, ULib) dispatches instead, and each does its work once a frame.

The render guard decides first: what it refuses (an add-on whose screen-space effects it keeps inert, a suppressed
target scope) is passed on to it unchanged, through a tail call so the guard still sees the add-on as the caller; it
answers through `NativeLoaderRenderGuard.WouldRefuse(level)`
([`_nativeloader_guard.lua`](../_nativeloader_guard.lua.md)).

Each call site is named once on the console, for example
`[nativeloader] RTX view models: render.UpdateScreenEffectTexture: read of the screen before the view models made after
them, so they stay path traced (lua/weapons/foo/cl_init.lua:120)`; at most 128 sites.

## Settings and commands

| Name | Default | Meaning |
|---|---|---|
| `nativeloader_guard_view_models` | 1 | 0 turns this off (also off while `nativeloader_guard` is 0) |
| `nativeloader_view_model_pass_status` | | Prints whether it is on, the counts of moved reads, left-out and named draws, and the named call sites |

`NativeLoaderViewModelPass` (global): `stats`, `sites`, `MAX_QUEUE`, `MAX_SITES`, `Flush()`.

## Tests

[test_view_model_pass.py](../../../../../tools/tests/test_view_model_pass.py.md) runs it in a mocked Garry's Mod
([view_model_pass_harness.lua](../../../../../tools/tests/view_model_pass_harness.lua.md)).
