# 0752. One menu for the selected character

31 December 2026 UTC

## Decision

The two right-click actions called **Bring to life** did different things. One started a fresh life.
The other handed a ragdoll to the standing controller. The old **Wake** also used the fresh-life request.

Use a single **Character** property. **State** reports the accepted condition and offers **Wake** for
reversible states. **Physics** separates **Bring to life**, **Stand up** and **Put down**. When Life
is switched off, keep the original controller-only **Bring to life**. Independent ragdoll actions stay
out of an NPC's menu, including on its temporary body. Leave the separate pose, physics and damage
tools where they were.

The [menu](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_ui.lua.md) captures one actor,
creation ID, binding generation, role, controller and accepted selection for every submenu. It checks them
again before applying even a local model preference. Checkmarks show accepted values and do not change
when a player submits a request. A menu held open polls only its target. The client has no background
menu scan.

Life actions use the selection token. Keep the two [Active property IDs](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active.lua.md)
as transports. Append the binding generation and selection token after the entity. A previous receiver
can read its original field. Current receivers reject a command missing its binding, re-evaluate ownership
and restrictions, and compare the current actor and controller before applying the operation.

Developer diagnostics can copy a local summary immediately. Only an explicit display request from
an authorized host or administrator can fetch a short server strain report. A late reply cannot replace
another character's readout or write the clipboard. The [fixture](../../tools/tests/test_character_menu.py.md)
also exercises long labels and all seven catalogs.
