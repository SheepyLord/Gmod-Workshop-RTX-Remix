# damage.lua

Bullet holes in Model Hotloader characters (GitHub issue 41;
[plan](../../../../../docs/handover/issue41-hotloader-damage-plan.md),
[ADR 0444](../../../../../docs/decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md) for the natives,
[ADR 0448](../../../../../docs/decisions/0448-bullet-holes-from-the-games-hits.md) for the hits in the game,
[ADR 0450](../../../../../docs/decisions/0450-bullet-holes-for-later-players-corpses-and-copies.md) for players who see a
character later, corpses, duplicates and saves,
[ADR 0451](../../../../../docs/decisions/0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md) for the pose
such a hit is traced in,
[ADR 0453](../../../../../docs/decisions/0453-bullet-holes-before-anyone-turns-them-on.md) for what the review before the
merge changed,
[ADR 0464](../../../../../docs/decisions/0464-a-layer-beneath-holes-and-where-a-cut-ends.md) for what a hole shows where a
model has no body and how deep a cut goes). Shots tear
holes in a character's clothing; RTX Remix draws the holes (runtime patch 0152) while the material and the PBR its albedo
finds stay as they are. **On by default** since ADR 0530 (off and not announced before). Both realms: the add-on's
autorun sends it to clients and includes it after [hands.lua](hands.lua.md); [damage_ui.lua](damage_ui.lua.md) holds
its settings tab and the parts window.

- **Settings:** `D.SETTINGS`, the server's (replicated; the host changes them): `mmdhl_damage` (the switch, 1), who takes
  holes (`_ragdolls`, `_npcs`, `_players`, `_corpses`, each 1) and `_blasts` (1). `D.CLIENT_SETTINGS`, each player's own:
  `mmdhl_damage_show` (1), `_size` (100 %), `_fray` (25 %), `_through` (1: inner layers cut too), `_depth` (12, 1-40: how far
  behind the first layer, in units of a person of 70; the natives end a cut at the body), `_beneath` (what shows where a
  model has no body: 0 its own skin, 1 a dark inside, 2 nothing; told to the natives, `DamageBeneath`, when the switch turns
  on and at every change, for all holes at once), `_parts`
  (0 clothing and accessories, 1 every part, 2 each character's own choice), `_holes` (64 per character),
  `_resolution` (512, 1024 or 2048; 0, the default, goes by the player's graphics, below). **None is archived**: the game would keep every value in `cfg/client.vdf` and
  `cfg/server.vdf`, changed or not, and a later default would never reach whoever ran an earlier one. What somebody changes
  is kept in `data/mmd_hotloader/damage_server.json` (the server's) and `damage_client.json`, read and checked at the next
  start, until it is back at its default; the file goes with the last of them. So the switch needed no move when its
  default became 1: whoever had turned it on is at the default now, and whoever turns it off from now on stays off.
- **How fine holes are** (`D.Resolution`, `D.Fitting`; ADR 0583): left alone, 512 texels with the graphics preset Low, 2048 with
  Ultra, else 1024. Remix tells Lua nothing of the preset it uses, so it is the one chosen on the RTX Remix tab on this map, or
  replayed from there at each start, else the one in Remix's own files (`user.conf`, where its menu saves, then `rtx.conf`; read,
  never written). A preset that says nothing of the card (Custom, Automatic, none): 512 on the loader's low performance tier, else
  1024. It looks when a hole is made, twenty seconds apart at most, and reads a file only when it changed. A preset chosen in
  Remix's menu and not saved is not seen. A torn part keeps the size it began with.
- **The switch:** while it is 0 nothing of the feature runs. `D.SetActive(on)` in each realm adds and removes everything:
  the server's hooks, the client's hooks. The client's look at its characters every half second runs only while one is here
  (`MMDHLCharacterAppeared`, `MMDHLCharacterGone`, [carrier.lua](carrier.lua.md#who-is-here-adr-0529)), and once more when
  the last one has gone. The server tells its clients when it turns (`MMDHL.DamageState`; a
  replicated value runs no change callback on a client), and a client reads it once when it has joined (`InitPostEntity`).
  Turned off, every character is whole on every screen; the logs stay, so turned on again it brings the holes back, but for
  players', whose lives nobody counted meanwhile.
- **Which entities:** `D.Kind(ent)` (server) names a Model Hotloader carrier's kind (a player, an NPC or NextBot, a corpse
  the server kept from one, a ragdoll); `D.Takes(ent)` is the switch and that kind's setting. A corpse each computer makes
  for itself, the game's default, is no entity of the server's and takes no new holes. On a server a player others cannot
  hurt (god mode, `PlayerShouldTakeDamage`) keeps their clothing.
- **Server:** each traced bullet (`PostEntityFireBullets`, every pellet on its own; the damage from the bullet or its
  ammo) on a carrier that takes holes goes to every player whose game has it (those who see the point, `AddPVS`, and those
  whose eyes or camera have the entity in sight, `TestPVS`, asked once a tick for each character) as `MMDHL.Damage`: the
  entity, the hit bone (a ragdoll's physics bone, an animated model's hitbox, else the nearest bone), the point and the
  direction in that bone's frame, the damage (0-1023), the kind (bullet or blast), the seed of the hole's edge and the
  server's serial (32 bits). Bullet damage that came without a traced bullet in its tick (`EntityTakeDamage`, a tick later)
  goes too; an explosion sends a hole or more (damage / 25, at most 6) toward random bones from the blast. At most 30
  hits a second per entity, 30 at once. A character a body stands in for (the Dynamic Active Ragdoll) takes none of its
  own: the body has them and passes their damage on; only what had it taken, before there was a body, is given to that.
  A ragdoll the game makes for a carrier that dies is a corpse (`CreateEntityRagdoll`).
- **The hit log (phase 4):** the server keeps each entity's last 64 hits (`D.Log(ent)`, in a weak table of its own: the
  duplicator copies an entity's fields into its copies by reference), dropped when the entity carries another character; a
  player's ragdoll carries none on the server and keeps the player's. A log has a number, new whenever its past changes. A
  client that gets an instance for a character asks for its log (`MMDHL.DamageLog`, at most 20 a second and 64 at once per
  player; the client asks 16 a second at most) and says which one it has and up to which serial; the server answers with
  what came since, or with all of another log, or not at all. Each player is sent `D.LOG_WINDOW` (16 KB) at a time, or one
  longer log, and more as their game says that one arrived. A corpse (`CreateEntityRagdoll`) and a player's ragdoll
  (`PostPlayerDeath`) take the log with its serials beside the hits they took themselves (`D.CopyLog`, the newest 64 in
  order), and so do a body that stands in for a character and the character it gives back (`MMDHLActiveTaken`,
  `MMDHLActiveReturned`, [active.lua](active.lua.md)); a player's next life starts without holes (`PlayerSpawn` clears
  them). Copies keep the log: the entity's `PreEntityCopy` is chained once (as [carrier.lua](carrier.lua.md) chains it; an
  NPC pasted in the same session has the function already, with the copied one's other fields) to store the
  entity modifier `MMDHLDamage` (`{version=2, asset=, hits={{bone, px, py, pz, dx, dy, dz, damage, kind, seed, pose, cloth},
  ...}, poses={...}}`; version 1 has no poses), which a paste or a loaded save restores through `D.CleanLog(data)`: every
  value checked, the last 64 kept, new serials and the old seeds.
- **The pose of a hit (ADR 0451):** `D.Pose(ent)`, read once a tick, is a list of whole numbers: the world's up in the
  frame of the carrier's root (bone 0) times 1000, then for each other bone the server has set up (`D.Bones(ent)`; one
  it has not reads as the entity itself) its index, its place beside the root (32 a unit) and its turn (65536 a full
  one). A hit shares its predecessor's pose while no bone has moved three quarters of a unit or four degrees
  (`D.SamePose`).
- **The word on a hole (ADR 0451):** the hair and clothing physics runs on each game, so the server never sees how a
  skirt hung. A hit painted as it happens gives what that game saw (`result.cloth`, rows of eight whole numbers, at most
  `D.CLOTH_BONES`, 126): the shot, how deep its cut began or that it cut nothing, how far its hole reached, and the model's
  bones under it. The game keeps it for its own repaints (the newest 2048 hits), where it comes before the log's, and the
  host's game tells its server (`MMDHL.DamageCloth`), which adds it to the hit; the server takes no other player's word, nor
  a second one. `D.CleanCloth` checks it (the shot first, then its cut, then bones; anything else is no word).
- **What goes with a log** (`D.Carried(hits)`, a copy and a save too): the hits' words, the newest first, then the poses of
  hits whose word does not name every bone under the hole (`D.SaysAll`), each pose once, in `D.LOG_ROOM` (48 KB) in all. A
  word that does needs no pose. Both are written as bytes (`D.PackPose`, `D.PackCloth`), put together once however many
  games they go to: 13 a bone and 16 a row.
- **Client:** hits are painted as they come, up to `D.LIVE_BUDGET` (4 ms) of a frame; the rest wait for the next frames, the
  characters in turn, each with no more hits than it may have holes (its newest), before any log's, and land on the corpse
  if their character died meanwhile; those of a character nobody draws any more go with it. `D.Apply(ent, hit, live)` gives
  `DamageHit` the hit on its bone (`options.at`; the natives take the shot from that bone as the pose they draw has it, 12
  units before a bullet's point, 40 before a blast's), a ray from the game's bones for a character that has shown no pose
  yet, and this player's options (radius 0.5 x sqrt(damage / 5) x size, the damage counted up to `D.MOST_DAMAGE`, 180, at
  least 0.2 and at most 6 units; fray; a fringe of 0.6 x the radius; the cut's depth or the first layer only, and a shot
  traced that much further behind the hit; the mask size; the parts rule, a character's own list from `data/mmd_hotloader/damage_parts/<asset>.json`). It keeps each instance's
  shots that painted texels, by the number `DamageHit` gives them (a hit on skin, or on cloth no setting lets tear, is no
  hole: it neither counts against the limit nor offers a clear); past the limit `DamageRebuild` puts the newest three
  quarters, as they were painted, into new masks at once, and the old masks are collected 0.75 s later. A hit for a
  character still loading is left to its log, and one the runtime had no mask for (`result.error`) to the next log. Every
  half second, while the switch is on and a character is here: what is known of instances that are gone is dropped, and for characters
  that appeared their log is asked for and their chunk index (`DamagePrepare`, on a worker thread).
  Hook `MMDHL.DamageHit(ent, result)` after each painted hit.
- **Players who see a character later (phase 4):** every half second the client asks for the log of each character it
  has a new instance for (one that joined, or whose game let the character go out of sight: the Hotloader releases a
  dormant entity's instance, [instances.lua](instances.lua.md)), at most 8 a tick, and again after
  `NotifyShouldTransmit`. What the server told it of a log before, it keeps and paints again at once. `D.Replay(ent, hits)`
  queues the hits the instance has not had (by serial: each instance remembers its newest 128), the newest up to the holes
  per character, and paints them in order at most 2 ms a frame. A hit's word (`options.cloth`: this game's own if it saw the
  hit happen, else the log's) and its pose as text (`D.PoseText(pose)`, made once: each bone as a matrix's rows), whichever
  it has, go to `DamageHit`, which traces it on the character as it stood then.
  A hit for an NPC or a player that gave its instance to its corpse (`TransferPresentation`) lands on the corpse
  (`D.Corpse(ent)`), and what is known of the instance follows it there. **Show holes on this computer** off clears every
  character; on again paints and asks for every log again.
- **Clearing:** `mmdhl_damage_clear` and the settings' button (`D.ClearAll()`) clear every character for good: in a game the
  player hosts the server empties every log and tells everyone, so nothing comes back with a character or a save; another
  player's own screen is cleared, and the server says up to which serial its logs' hits stay away. The right-click entry
  **Clear bullet holes** clears one character for everyone (`D.ClearFor`, `MMDHL.DamageClear`; one that has hits, checked with
  `CanProperty` and the game's own reach, for a player's character too, which the game's menu never targets; two a second for
  each player, five at once); a corpse only this game has is cleared here. `D.Clear(ent)` is this screen alone, by the native
  instance `ent` has now: a player's next life does not clear the corpse, which has the one they died with.
- **Right-click entries:** Clear bullet holes (a character with holes) and **Bullet holes: parts that tear...** (with
  the switch on and holes shown), which opens [damage_ui.lua](damage_ui.lua.md)'s window; in the language the player chose
  for the add-on (`i18n.lua`, `addGamePhrases`).
- **Test commands** (`mmdhl_damage_test`, 0, not archived): `mmdhl_damage_shoot [radius] [depth] [fray] [tearable]`
  shoots along the view at the nearest imported character before the world and writes its result to
  `data/mmdhl_damage_test/shoot.json`; `mmdhl_damage_stats` writes the runtime's counters, the renderer's damaged draws
  and each character's damaged parts to `data/mmdhl_damage_test/stats.json`.
- **Tests:** [`tools/tests/test_hotloader_damage.py`](../../../../../tools/tests/test_hotloader_damage.py.md) with
  [`hotloader_damage_harness.lua`](../../../../../tools/tests/hotloader_damage_harness.lua.md) under LuaJIT.

Without RTX Remix's masks (no runtime, or one before patch 0152) nothing is painted; the server still sends hits.
