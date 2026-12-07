# 0372. Hidden debug windows hide the actors' tags too

- Status: Accepted 2026-12-07, for GitHub issue 31 ("VMD player in debug mode with Hidden menu should hide all
  elements including tags on top of the NPC"), the user's own issue, given to this round by the coordinating session.
- Extends [ADR 0264](0264-hide-the-debug-windows-and-stay-in-debug-mode.md): its windows hide as
  before.

## Context

ADR 0264 lets the Advanced MMD Animation Player's debug mode hide its two windows (Hide windows, the context menu's
key, the player's own key, `mmdvmd_debug_panels`) so the player can move and take screenshots with the pose held.
Three of the player's drawings stayed on the screen:

- the tag above every assigned actor (`#<index> <motion>` and its build status), drawn in 3D2D from
  `PostDrawTranslucentRenderables` (`MMDVMDNPCAssignedActorLabels`, `cl_menu.lua`);
- the actors' coloured outlines (`PreDrawHalos`, `MMDVMDNPCAssignedActorHalos`);
- the build progress bar (`HUDPaint`, `MMDVMDNPCBuildProgressHUD`) while a motion builds.

## Decision

While `MMDVMDNPC.DebugWindowsHidden()` is true, those three draw nothing; they come back with the windows, by every
route that shows them again. Nothing else changes: the tags and outlines still show outside debug mode and with the
windows shown, `mmd_vmd_npc_show_halos` keeps its meaning, the hidden-windows notice still names the key for six
seconds.

## Consequences

- A screenshot in debug mode with the windows hidden holds the scene alone.
- A build that finishes while the windows are hidden reports its end as before (notification, chat); its bar is not
  shown until the windows are.
- Test: `tools/tests/motion_tab_harness.lua` scenario `debug_tags` (`test_motion_tab.py`), which fails on the
  earlier `cl_menu.lua` ("tags above the actors with the windows hidden").
