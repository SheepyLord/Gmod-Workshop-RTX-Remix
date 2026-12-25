# 0393: The player's copies are the player's at any distance

- Status: Accepted 2026-12-12 (GitHub issues 39 and 40, "Will fix today" on both; the user's "Address issues #40 and
  #39 first" and, after the reports could not be reproduced, "No, ship the guard")
- Package only: the runtime part's Remix layer (`packages/runtime/layers/classic_remix_defaults.conf`), pinned by
  [`tools/remix_defaults.py`](../../tools/remix_defaults.py.md). Applies [ADR 0043](0043-player-body-viewmodel-and-shadows.md)
  and [ADR 0252](0252-the-weapon-copy-draws-only-with-its-private-textures.md) to how the runtime tells the player's
  pieces from other objects. A guard: the reports' cause was not reproduced.
  One second, pale weapon seen on 2026-12-25 was a view model that the renderer had kept from the time its shaders
  compiled (runtime patch 0204); whether it is these reports' cause is not known.

## Context

Two players reported a second weapon in first person: the held weapon's world model floating in front of the
camera, at the hand and aimed where they look, with every weapon (GitHub issue 40, the public branch, a Model
Hotloader character as the player model) and with the physics gun and the tool gun (issues 38 and 39, gm_poolrooms
and gm_bigcity). Every screenshot looks down, where the hand is in view. Issue 38 predates the packages of 2026-12-11.

The RTX fixes draw two client-side copies of the local player in first person: the body copy (`rtx_pseudoplayer`)
and the weapon copy (`rtx_pseudoweapon`), with private textures that carry Remix's player-model category (the body
copy's also the player-body category). The runtime keeps such pieces out of the camera's view and lets them cast
shadows and show in reflections. The floating model is where and how the weapon copy is drawn.

The runtime hides a player-model piece only while it lies within `rtx.playerModel.horizontalDetectionDistance` (34
units) across and `rtx.playerModel.verticalDetectionDistance` (64) up or down of the body piece it finds
(`InstanceManager::filterPlayerModelInstances`); a piece outside that becomes an ordinary opaque object in the view.
The test tells Portal's held gun from the guns on pedestals, which share its textures. It measures each piece's
transform, not its geometry: a fixed-function draw's transform is `D3DTS_WORLD`, the first bone of a draw skinned on
the GPU and the map's origin for one skinned on the CPU. So the test can fail when the two copies are skinned in
different ways or when the body copy is moved (the body height offset, `rtx_pseudoplayer_offset_z`, up to 64 units in
the menu); in GMod nothing but the private copies carries these categories (ADR 0043), so there is nothing for it to
tell apart.

In a copy of the public build (2026.12.03) with the published package, the copies stayed out of view in every
configuration tried: gm_construct and gm_poolrooms; the default player model and a Model Hotloader character; cheats
on, and off before the map loads as a map started from the main menu runs (`mat_softwareskin` then 0); Hardware
Skinning (`r_forcehwskin 1`) with cheats off; a four-slot listen server; screenshots in the first five seconds after a
weapon switch. Both copies carried their categories in each. The reporters' trigger is not known.

## Decision

The package's Remix layer sets both distances to 1,000,000 units, farther than any map reaches, pinned by
`tools/remix_defaults.py` (`PLAYER_DETECTION`) as the other player options are. Every piece that carries the
player-model category counts as the local player's wherever the runtime measures it, so the one runtime test that can
put a categorized copy back in the camera's view no longer applies. The reporters are asked for what this guard does
not cover (below).

Not chosen:

- **Waiting for the reporters before any change.** The user chose to ship the guard now.
- **Holding `mat_softwareskin` at 1 after a menu start** (the native module could set it past the cheat flag). The
  runs with it at 0 showed nothing, and it would change how every model is skinned.
- **No player-body category on the body copy** (the runtime then finds no body and tests nothing). A body texture from
  a player's own `rtx.conf` or `user.conf` (the classic install's captures) would bring the test back.

## Consequences

- The weapon copy and the body copy stay out of the player's own first-person view wherever the runtime measures them,
  and keep their shadows and reflections. A third-person view is unchanged: the copies are not drawn there.
- A texture a player tags as Player Model themselves (Alt+X) is hidden from the camera wherever it is drawn, also on
  other players, NPCs or props far away. A player's own `rtx.conf` or `user.conf` still overrides both distances.
- Remix's virtual player copies for its ray portals and its backward offset, the other users of the body piece, are
  off in GMod (no ray portals, `rtx.playerModel.backwardOffset` 0) and unchanged.
- Not covered: a copy whose private textures never get their category, and a floating model that is not the copy at
  all. Unticking Pseudoweapon Enabled (the spawn menu's RTX Remix tab > Rendering > Base Options) tells the two apart
  for a player who still sees it.
