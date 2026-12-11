# 0381. The MMD flashlight's settings in the RTX Remix tab too

- Status: Accepted 2026-12-10, the user's QoL request of the same day (item 4 of the round). Package only
  (`packages/character-motion-importer`, `mmd_vmd_npc/cl_flashlight.lua`, the tool's panel and the player's texts).

## Context

The user: "Advanced MMD animation player has a RTX light, make the menu also accessible in the RTX Remix top bar in
the spawnmenu, all settings are connected." The light's settings (ADR 0209: the MMD flashlight that follows the
camera motion and the dance camera, its toggle key, presets, uniform character lighting, the rim light, the beam,
RTX shaping, colour and offsets) were only on the RTX Lighting sub-tab of the Advanced MMD Animation Player's tool
panel. Every one is a client convar `mmd_vmd_npc_flashlight_*`. The spawn menu's RTX Remix tab is the companion's
(ADR 0022); other parts add their pages to it from `PopulateToolMenu` (the blood page, VR, the sky).

## Decision

1. **One builder for both pages.** `MMDVMDNPC.BuildLightingControls(panel)` (cl_flashlight.lua) makes the controls; the
   tool's RTX Lighting sub-tab calls it, and so does a page **MMD flashlight** in the RTX Remix tab's **Lights**
   category (`mmd_vmd_npc_lighting`). The two cannot drift apart.
2. **Connected through the convars.** Each control is bound to its convar, so a change on one page shows on the other
   while both exist: the checkboxes and sliders follow their convar themselves, the toggle key's binder now does too
   (`DBinder:SetConVar`, GMod's `ConVarNumberThink`), and a preset only sets the convars, which both pages then show.
3. **RTX starts only**, as the rest of the tab (ADR 0206): the page is registered when `NativeLoaderRTXStart()` says
   so. The player's own panel keeps the sub-tab in every start.

## Consequences

- One new text, the page's name, in the player's nine languages, translated by Claude (not reviewed by a person).
- The RTX Remix tab's wrapper prepares the page's fonts as for its other pages.
- Tests: `tools/tests/test_mmd_lighting_page.py` (the real `cl_flashlight.lua` in a mocked GMod: one page under
  RTX Remix > Lights, the same controls and convars as the sub-tab, nothing without RTX) and a run in a copy of the
  public build (both pages showing the same Rim light after its convar changed; the report's pubK).
