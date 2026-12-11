# 0383. Edit Bones says why it could not start

- Status: Accepted 2026-12-10, the user's QoL report of the same day (item 3 of the round). Package only (the
  companion's `lua/autorun/server/nativeloader_edit_bones.lua`).
- Report: [qol-2026-12-10-report.md](../handover/qol-2026-12-10-report.md).

## Context

The user: "Failed to initialize bone manipulation widget when right click in context menu to edit bones." Their
screenshot: Edit Bones chosen on an imported character lying on the floor, with the Dynamic Active Ragdoll on ("Bring to
life" in the menu), and that line in the chat.

- Garry's Mod's Edit Bones (`lua/autorun/properties/bone_manipulate.lua`) makes a `widget_bones` entity and calls its
  `Setup` (`lua/entities/widget_bones.lua`), which makes a `widget_bone` entity for each bone with a parent that the
  model draws at its first level of detail. That line is said only when one of those `ents.Create("widget_bone")`
  returns NULL; Edit Bones then removes what it made. It cannot say more.
- `ents.Create` returns NULL when the class is unknown or when the engine refuses an entity. The public build's
  `server.dll` (27128702, the user's branch) counts the networked entities in use before it makes one and refuses it once
  8,185 are in use in a single-player game (8,186 less a value of the game's globals, the player slots by the measure);
  its console line is "Not creating entity '%s' - too many edicts! (%i
  current, %i allocated, %i max)".
- Not reproduced in the user's flow: in the PoC (x86-64) and in a copy of the public build, Edit Bones started on a
  vanilla ragdoll (37 widgets) and on a Model Hotloader character (54), with the Dynamic Ragdoll Collision Joint and the
  Dynamic Active Ragdoll off and on; spawning and removing them left the entity count where it was (293 entities, 147
  networked), and removing a ragdoll while Edit Bones was on it removed its widgets too.
- No add-on in the user's subscriptions or add-on folder replaces `ents.Create`, `scripted_ents.Register`, the
  widget files or Edit Bones, or refuses a class through `PreRegisterSENT` (all 808 `.gma` files and the loose add-ons
  read on 2026-12-10).
- Reproduced in the copy of the public build by filling the game with networked entities: the engine refused the
  8,038th prop (8,185 networked entities in use), Edit Bones on a ragdoll said the user's line after the engine's
  "Not creating entity 'widget_bone' - too many edicts! (8185 current, 8185 allocated, 8192 max)", and with the
  entities removed it started again.

So in the user's game Edit Bones met the engine's entity limit: a scene that holds about 8,150 networked entities
leaves too few for a character's 30 to 60 widgets while one more prop still spawns. Which entities filled it there
cannot be read after the fact; the engine's own console line comes just before Edit Bones' (not read here: the
user's console log is theirs).

## Decision

1. When Edit Bones' `Setup` fails while a player's request runs, that player gets a second chat line, also on the
   server console, with the reason:
   - the networked entities in use when it began, the ones Edit Bones needs for this model and the three classes
     with the most networked entities, when those reach 8,064 (Garry's Mod's documented range for the refusal);
   - that the class `widget_bone` is unknown, when it is;
   - otherwise the count, and that the console says why.
2. It wraps Edit Bones' `Receive` (to know who asked and to speak after Edit Bones' own line) and the stored
   `widget_bones.Setup` (which each new widget copies), once, at `InitPostEntity`. Nothing else of Edit Bones changes.
3. In the host's language (the companion's catalogs), as the leftovers notice does; at most 250 characters.
4. No cleanup of widgets: removing an entity already removes the widgets on it.

## Consequences

- The next time, the line names what fills the game, so the player can remove it or report the add-on.
- An add-on that leaks networked entities shows up as the first class of the line.
- Edit Bones itself still cannot start in a full game; nothing raises the engine's limit.
