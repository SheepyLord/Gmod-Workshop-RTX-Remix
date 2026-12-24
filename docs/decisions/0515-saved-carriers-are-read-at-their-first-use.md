# 0515. Saved carriers are read at their first use

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** The Model Hotloader's Lua, the MMD animation player's look at a carrier. Package only.
- **Extends** [0099](0099-saved-characters-load-on-first-use.md) and
  [0326](0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md).

## Context

- Each character that was ever spawned leaves a carrier: a compiled model with its manifest, `rig.json`, some 250 KB of
  JSON and 300 to 350 KB of Lua tables. A large library has hundreds; the one this was measured on has 467.
- A map's start decoded all of them on the host, and the player's own client decoded them again for the NPC tab and the
  player-model selector. Both kept them until the map ended.
- The menus need a name, a model path and a role. A spawn needs the whole manifest, for that one character.

## Decision

1. **Published NPC and player-model entries hold a brief:** key, asset, model, name, role, version, generator, material
   archive and animation profile, marked `brief`. The manifest is read at the first real use, where the spawn waits for
   the carrier's files anyway. It must name the same asset and model as the brief.
2. **`mmdhl.rigs` holds only whole manifests**, the last sixteen asked for. An entity keeps the one it uses itself.
   `GetRig`, `GetRigForModel` and the public hooks answer with whole ones, as before. `mmdhl.PrimeRig` reads one ahead of
   a spawn.
3. **The briefs are kept in `data/mmd_hotloader/rig_index.json`** under the rules of
   [0514](0514-the-library-keeps-briefs-of-its-characters.md). The host writes it during the map's load, before its own
   client asks. Nothing is mounted, spawned or attached from it.
4. **A character's other entries are found among its own**, not by comparing it with everyone's.

## Consequences

- With 467 saved carriers the server's live Lua heap after a map's start is 14 MB instead of 160 (counted in one session
  each).
- Nothing changes for a save, a duplicate or an NPC that names a carrier which is gone. It is refused in the same words
  ("Cached model carrier is missing or outdated. Reapply/import the model."), and the entity a paste made for it is
  removed. On another player's server the client asks for the carrier again, as before. `server_missing_carrier` and
  `client_missing_carrier` in `tools/tests/test_mmd_lazy_load.py` cover it.
- One case differs: somebody deletes a carrier's files by hand while the map runs, before that map used it. With all its
  files gone it was refused before too, as "Cannot mount model carrier." With only `rig.json` gone it still spawned from
  memory, and the spawn wrote the file again. Both are now refused as missing.
- An add-on that looks a carrier up in `mmdhl.rigs` by itself can find nothing there; the functions named above are the
  way to ask.
