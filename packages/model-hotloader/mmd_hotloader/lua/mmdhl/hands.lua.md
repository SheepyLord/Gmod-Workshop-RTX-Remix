# hands.lua

Physical fingers for Model Hotloader ragdolls, P1 of [the plan](../../../../../docs/handover/physical-fingers-plan.md)
([ADR 0419](../../../../../docs/decisions/0419-physical-fingers-for-hotloader-ragdolls.md)): part of the Dynamic Ragdoll
Collision Joint, off by default. The natives simulate the fingers (`source/mmdhl/native/hands/`); this file chooses the
ragdolls, reports what is near their hands and owns the switch, the settings' effects and the view. The add-on's
autorun sends it to clients and includes it in both realms after [anatomy.lua](anatomy.lua.md).

- **The switch:** the host's `mmdhl_realistic_ragdoll_physical_fingers` (`anatomy.lua` `A.SETTINGS`, 0, archived,
  replicated) acts only while the Dynamic Ragdoll Collision Joint is on. Each player's own `mmdhl_physical_fingers_quality`
  (2 physical, 1 relaxed only), `_range` (400 Source units), `_count` (4 ragdolls) and `_view` (0) are in
  `A.CLIENT_SETTINGS`. `H.Refresh()` starts or stops everything; `anatomy.lua` calls it from its one-second sweep and
  when the joints go on or off. While stopped nothing is hooked and the natives do nothing. Since the user found them
  buggy (2026-12-20, [ADR 0436](../../../../../docs/decisions/0436-experimental-finger-settings-on-a-hidden-tab.md)) these
  settings are on the hidden Experimental fingers tab of [anatomy_ui.lua](anatomy_ui.lua.md), shown only while
  `mmdhl_experimental_fingers` is 1 or one of them is on.
- **Spawns (server):** `H.SpawnOptions(options)`, called by `server.lua`'s spawn, sets `options.palmHands` for a
  ragdoll spawned while the joints and the switch are on: the natives' fitter ends each hand body at the knuckles, so
  a hand rests on its palm.
- **Choosing (client, every 0.25 s):** the nearest Model Hotloader ragdolls within the player's range, at most their
  count, each told to the natives with `SetHands(instance, true, leftMode, rightMode, lift, contacts)`; the others are
  let go (`SetHands(instance, false)`) and keep `anatomy.lua`'s relaxed fingers, which let go of a ragdoll when it is
  taken (`A.LetFingers`) and skip it while `H.Holds(ent)`. A ragdoll whose hands cannot be built is not asked again;
  an instance that changes lets the old one go. The modes: 0 (no Dynamic Active Ragdoll) holds a pose another tool
  set, 1 is passive, 2 holds the drawn pose; the Dynamic Active Ragdoll's hand code (`MMDHLActiveHands`,
  `active_model.lua` `M.HandOf`) makes its relaxed and limp hands passive and every other state held.
- **What a hand may rest on (client, every frame):** the map is read once a map (`HandsLoadMap` with a reader over
  `file.Open('maps/<map>.bsp', 'rb', 'GAME')`); Model Hotloader characters the natives read themselves; the other
  entities within `H.REACH` units of a hand that are drawn (not no-draw, not fully transparent, not a brush, not a
  Model Hotloader character, not the local player's own weapon in first person) go to `SetHandsProps` with their
  matrix and, for models with bones, every bone's matrix; the map's static props near a hand come from
  `HandsStaticProps` every half second.
- **Meshes:** a model the natives ask for (`HandsMissingMeshes`) is read with `util.GetModelMeshes` at its body groups,
  one model every `H.MESH_GAP` seconds, its triangles turned from Source's clockwise order, each triangle's dominant
  bone and each bone's bind matrix for a skinned model; under RTX Remix two incremental garbage-collector cycles follow
  (the Mesh Separator's settle). A model is asked once.
- **The view:** with `_view` on, each simulated hand's capsules are drawn after the HUD (`PostDrawHUD`, the camera
  captured in `RenderScene`), as the bone tools' overlays are under RTX Remix (ADR 0375): red where a segment touches
  something, else amber, green and blue from the knuckle to the tip.
- **Tests:** [`tools/tests/test_hotloader_hands.py`](../../../../../tools/tests/test_hotloader_hands.py.md) runs
  [`hotloader_hands_harness.lua`](../../../../../tools/tests/hotloader_hands_harness.lua.md) under LuaJIT.
