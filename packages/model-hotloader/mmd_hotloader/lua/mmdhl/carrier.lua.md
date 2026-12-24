# carrier.lua

The Model Hotloader autorun includes this file in both realms. It tracks character entities, binds rigs and
provides the model, pose and material helpers. The host attaches carriers and saves their state. The client
loads the presentation code. It has no standalone command or exit code.

`mmdhl.Entities()` checks known characters at each new client frame or server tick. The host also checks
new candidates once. The add-on calls `mmdhl.NoteCarrier` when it attaches a model or gives one to a corpse,
so a second query in that tick sees the change. The network change hook runs before the value changes.
It marks an entity for repeated checks for half a second in both realms. An explicit server call to
`mmdhl.InvalidateEntityList()` still requests a full check.

Each side also visits ordinary candidates in turn in case a notification never reached it. One pass takes
at most 32 host ticks that ask for the list or 600 client frames, so an unannounced change is found within two
passes. Both still look for newly eligible
entities every five seconds. The host returns a fresh list in entity index order and filters out any
character removed or cleared since the last query.

## Saved carriers (ADR 0515)

A carrier's manifest (`rigs/<key>/rig.json`) is some 350 KB of tables and takes 5 to 8 ms to decode. A
library has hundreds of saved ones, and both realms of a hosted game held every one of them.

| Call | Answers with |
|---|---|
| `mmdhl.GetRig(ent)`, `mmdhl.GetRigForModel(model)`, `mmdhl.LoadRig(key)` | the whole manifest, from memory or from disk; nothing may write into it |
| `mmdhl.PrimeRig(key)`, `mmdhl.PrimeRig(nil,asset)` | the same, decoded now for a spawn about to come: one carrier, or those an asset's published entries name |
| `mmdhl.RigBrief(key)`, `mmdhl.RigBriefForModel(model)` | a brief (`brief=true`): key, asset, model, name, role, version, generator, archive and animation profile |
| `mmdhl.CompleteRig(rig)` | the manifest behind a brief, or nil when it is gone or is another character's; a manifest answers with itself |
| `mmdhl.BriefRig(rig)` | the brief of a manifest |

`mmdhl.rigs` and `mmdhl.rigsByModel` hold whole manifests only, and only those that something uses (an
entity, a corpse, a player's choice) and the last sixteen asked for. Published NPC and player-model
entries (`mmdhl.actorRegistrations`) hold briefs.

The briefs of all sessions are in `data/mmd_hotloader/rig_index.json`, so a map's start and the menus
decode only what is new. The file is a cache: a row counts only while the `rig.json` has the size and
time it was made from and every field has its type, and a missing or damaged file means that every
carrier is read. The server writes it at a map's start, before the player's client asks, and each
realm when the map ends if it read a new one, never in between. A realm reads it again before it writes, beside its place and with a check, so neither loses the other's rows
and a write cut short never becomes the index. Nothing is mounted, spawned or attached from it.
