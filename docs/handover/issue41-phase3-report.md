# GitHub issue 41, phase 3: bullet holes from the game's hits (2026-12-21)

Phase 3 of [issue41-hotloader-damage-plan.md](issue41-hotloader-damage-plan.md), started on the user's "Start phase 3"
of 2026-12-21 after [phase 2](issue41-phase2-report.md). Built by Claude on the branch `issue41-plan`, merged on
2026-12-22 ([the merge](issue41-phase4-report.md#the-merge)).
[ADR 0448](../decisions/0448-bullet-holes-from-the-games-hits.md) (Accepted). The feature stays off by default
(`mmdhl_damage` 0) and is not announced (the user's decision of 2026-12-20): no changelog line, no README or Workshop
text. No runtime or loader change.

## What was built

- **Hits in the game** (`packages/model-hotloader/mmd_hotloader/lua/mmdhl/damage.lua`, both realms;
  [its page](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/damage.lua.md)):
  - the server takes every traced bullet on a Model Hotloader carrier (`PostEntityFireBullets`, each pellet on its own),
    bullet damage that came another way (a tick later, unless a traced bullet hit that entity in the tick) and
    explosions (holes toward random bones from the blast); at most 30 hits a second per entity;
  - each hit goes to the players who see its point as the entity, the bone it hit, the point and direction in that
    bone's frame, the damage, the kind and a serial that seeds the hole's edge alike everywhere;
  - each client finds the hit on its own pose and paints it with the phase 2 natives, with its player's settings; a
    character still loading gets its hits once it has loaded (up to 5 s); only a hit that painted texels is kept as a
    hole; past the holes per character the newest three quarters are painted again at once and the old masks destroyed
    half a second later.
- **Settings** (`damage_ui.lua`, [its page](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/damage_ui.lua.md)): a
  **Bullet holes** sub-tab of the library's Physics & Performance tab and a section on the Utilities Character Models
  page. The server's, which only the host changes: the switch (off), ragdolls, NPCs, players and corpses, explosions
  (on). Each player's own: show holes, hole size (100 %), ragged edge (25 %), cut through inner layers (on), parts that
  tear (clothing and accessories, every part, or each character's own choice), holes per character (64), hole texture
  (512). Clear all holes, Restore Defaults.
- **Right-click entries**: Clear bullet holes (for everyone who sees the character, checked with `CanProperty`) and
  Bullet holes: parts that tear... (a window of the character's parts, ticked as the default rule or the player's last
  choice says; kept per character on that computer).
- **Texts**: 48 phrases in the seven catalogs (English, French, Japanese, Korean, Russian, Simplified and Traditional
  Chinese), in the catalogs' own style and terms.
- **Natives** (the same `source/bullet-damage.patch`, now phases 2 and 3): `DamageRebuild` (every kept hole painted into
  new masks and swapped in at once, one upload per part, the old masks retired for half a second), `DamageCollect`,
  `DamagePrepare` (a model's chunk index built on a worker thread when a character appears with the switch on),
  `DamageParts`, and `firstPartOnly` for Cut through inner layers off.
- **The standalone add-on** (Procedural Bodygroup Destruction, the package's `procedural-bodygroup-destruction` part):
  `BBS.GetDamageTargetKind` returns nothing for a Model Hotloader carrier, so neither its server nor its clients take a
  carrier's hits or try to read its empty mesh.

## Tests

- **C++** (`mmdhl_damage_tests`): 221 checks, all pass (phase 2's and the rebuild, a retired mask, an empty rebuild,
  clear, the first layer only).
- **Lua under LuaJIT** ([hotloader_damage_harness.lua](../../tools/tests/hotloader_damage_harness.lua.md), three
  scenarios run by [`test_hotloader_damage.py`](../../tools/tests/test_hotloader_damage.py.md)): the settings' defaults;
  which entities take holes; a traced bullet's message in its bone's frame and back in the world; the ammo's damage;
  nothing for other entities; the rate limit; the fallback a tick later and not twice; an explosion; the clear; the
  client's options from the player's settings and a character's own parts; the hole limit keeping the newest in order;
  a loading character's hit painted once it loads; clears; nothing without the runtime's masks.
- **Python**: `test_hotloader_damage.py` (11 tests: the above, the bindings, the split draw, the files loaded in both
  realms, every phrase in the seven catalogs, the add-on leaving carriers alone, nothing announced).
- **In the PoC** (a test package from the branch, the public build, gm_construct, `mat_queue_mode 2`), with the character
  the add-on comes with as a frozen ragdoll and a server helper that fires real bullets from the player
  (`FireBullets`) and an explosion (`util.BlastDamage`):
  - **The switch off** (its default): five bullets, no hole.
  - **On**: six bullets made six holes in her dress, the cut going on through her inner skirt; one shotgun shell's eight
    pellets made six more (two missed her), the pants under the dress cut too; the explosion's one ray (one at its damage)
    met her body first and tore nothing, as the rule says (an explosion's holes need cloth on the side that faces it); in
    this run it still counted as the 13th hole (see after the runs, below).
  - **Counters**: every masked draw bound (31,449 in the run), none without a draw, none stale.
  - **Time per hit**: the first 4.4 ms (the chunk index was already built in the background when she appeared; phase 2
    paid 21-27 ms for it at the first shot), then 0.7-1.8 ms.
  - **Frame time**: 6.19 ms (median 6.09) with 13 holes and 6.20 ms (6.08) after the clear, same camera.
  - **The limit**: at 8 holes per character, the hits past it left 6, painted again (2 parts, 2 masks alive); the old
    masks were collected within 1.5 s.
  - **The right-click entry's own path** (the client's Action, the server's Receive, every client's clear): 0 holes,
    0 masks after it.
  - **The add-on's check**: on the server and on the client, `BBS.GetDamageTargetKind` gave nothing for the carrier; the
    Hotloader's `D.Kind` gave `ragdolls`.
  - **Windows** (a second, short launch with the HUD drawn; the first hid it, and the windows with it): the Bullet
    holes sub-tab with its rows and a green status line, and the parts window for the character: her face, eyes, hair,
    body and skin unticked, her ornaments, socks, pants, dress layers and flowers ticked as tearing by default. No Lua
    error in either launch.
- **After the runs**: the explosion's hit above showed that a hit that painted nothing was kept as a hole, counting
  against the holes per character and offering Clear bullet holes for a character without one. `D.Apply` now keeps
  only a hit that painted texels. The harness checks it (its new check fails without the change: verified on a copy of
  the file without it); the PoC was not run again for this three-line change.
- **The gate**: `tools\test.ps1 -Config Release` was stopped two minutes in (the conventions had passed, 1 of 64 C++
  tests had run) and not run again in this round. What ran instead: `check_repo.py`, `inputs.py verify` (17 parts, 0
  problems), the 221 C++ checks of `mmdhl_damage_tests` (development build) and the Python tests that read the files
  this phase changed (475 run, 2 skipped, none failing). The full gate is due before a merge.

## What was not tested, and limits

- NPCs and players as targets in a game: this round's PoC shot a ragdoll, and this line said that the harness covers their
  kinds and settings, which it did for an NPC's kind alone. An NPC was shot in phase 4's runs, a player in those of
  [the review before the merge](issue41-phase4-report.md#the-review-before-the-merge), whose harness has all three kinds.
- Weapon bases with their own bullets (ARC9's physical bullets, TFA, MW Base): the fallback covers bullet damage that comes
  without a traced bullet, untested in a game.
- A second player: each hit goes to the players who see its point; a listen server with a second copy joining is
  phase 4's test with the late joiner's replay.
- Corpses: a corpse the server keeps is a corpse to the settings; a client-side corpse, the game's default, takes no server
  hits, and phase 4 left it so: the Corpses setting does something only with the game's **Keep Corpses** on.
- The default of Cut through inner layers is on, as a bullet goes through every layer; on this character a hole then
  shows her unlit inside. Off, a hole shows the layer under it.
- Explosions make few holes on clothing that does not face them; their rays go toward random bones.

## Next

Phase 4 (the user's word first): players who join later (the server keeps the last 64 hits per entity and replays them),
the holes kept from an NPC to its client-side corpse, duplicates and saves.
