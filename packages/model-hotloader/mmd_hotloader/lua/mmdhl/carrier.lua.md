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

## Who is here (ADR 0529)

`mmdhl.CharacterKind(ent)` says what a character is at the moment, in either realm: `kind, of, hidden`, or nothing for an
entity that is no character (hands and view models included).

| Kind | What it is | `of` |
|---|---|---|
| `npc` | an NPC or a next bot | |
| `player` | a player | |
| `ragdoll` | a ragdoll of its own, also one brought to life ([active.lua](active.lua.md)) | |
| `body` | the ragdoll that stands in for a living NPC ([active.lua](active.lua.md)) | the NPC |
| `corpse` | the ragdoll an NPC or a player left, the server's or this game's alone | who died, while still there |
| `dancer` | the model that dances in a player's place (the motion player's `prop_dynamic`) | the player |
| `copy` | another add-on's copy of a player's model, on this screen alone (`player_copies.lua`) | the player |
| `preview` | an editor's model, on this screen alone | |
| `prop` | any other entity that wears a character | |

`hidden` is true while nothing is shown of it: an NPC a body stands in for, a player a model dances for or who is dead (the
corpse is shown), whatever the server set to no-draw. The bone followers of a model (`phys_bone_follower`, its hidden
physics) are nobody. The networked `MMDHLRole` does not tell the kind: `persistence.lua` writes it again for every entity it
binds, a tick after its creation.

Three hooks say when one comes, becomes something else and goes, so that nothing has to look through the map for
characters or run while there is none:

- `MMDHLCharacterAppeared(ent, who)`
- `MMDHLCharacterChanged(ent, who, was)`
- `MMDHLCharacterGone(ent, who)`

`who` holds `ent`, `kind`, `of`, `hidden`, `asset`, `rig` (its key), `generation` (a number of its own for every life:
a spawn, another character, a respawn, a corpse; `mmdhl.NewGeneration` on the server), `driven` (the active ragdolls' engine moves it) and `dancing`; on a client also
`instance` (the native one) and `from` (whose native instance it took over, with its hair, holes and all that lives in
there; nil for one of its own; handed on twice in a frame, the one who was known to have it). It is one table for as long as the character is here and always holds what is so now; `was` is a copy from before
the change. Listeners read it and never write to it.

- **Where.** On the server a character is here while an entity carries one. On a client it is here while its world is: it
  has appeared once it can be posed, and is gone when it is out of sight for good ([instances.lua](instances.lua.md); one the
  server hides is no longer sent and counts as out of sight), removed, or when another entity took its world over. A value
  that tells its kind can arrive some frames after it (a dancer is a `prop` for a frame or two): that is a change. (Whom a
  model dances for is an old networked value, of whose arrival nothing tells: such a one is looked at again for some seconds.)
- **When.** On the server at the zero timer after it happened, when all of a spawn, a death or a takeover is done: one
  event for an entity, however many of its values changed. On a client in the frame it happened in, at the end of
  `mmdhl.UpdateClientInstances`, before the frame's poses are taken. An entity that is removed is told of at once, while it
  is still valid (after a client's full update a frame later: `who.ent` is `NULL` then), and never again, though it stays
  valid until the tick ends and values may still be set on it. One made and removed within a tick is not told of at all.
- **Order.** Whoever takes over from another appears before that one goes, so what is kept of the one can go to the other.
- **A listener** can be running inside any hook: whatever removed an entity there told of it. So it **adds hooks from a zero
  timer** (`timer.Simple(0,...)`: the game walks an event's table while it calls it, and a hook added to it then can cost another
  one its turn or give it two); taking one away, or putting back one that is there, is safe. What it returns is not looked at,
  and one that fails is reported and costs the others nothing: each is called by itself (`hook.Run` ends at the first that
  fails).
  One that is switched on later finds everybody who is here in `mmdhl.Characters()`, `{[ent]=who}`; `mmdhl.AnyCharacter()`
  says whether there is one.

Nothing runs for this while nothing happens: the networked values that tell who somebody is
(`EntityNetworkedVarChanged`), an attachment (`mmdhl.NoteCarrier`), a removal and the client's instances note the entity
(`mmdhl.NoteCharacter`), and `mmdhl.SettleCharacters` looks at the noted ones. What no value and no removal told of, the
server's list finds.

## Saved carriers (ADR 0515)

A carrier's manifest (`rigs/<key>/rig.json`) is some 350 KB of tables and takes 5 to 8 ms to decode. A
library has hundreds of saved ones, and both realms of a hosted game held every one of them.

| Call | Answers with |
|---|---|
| `mmdhl.GetRig(ent)`, `mmdhl.GetRigForModel(model)`, `mmdhl.LoadRig(key)` | the whole manifest, from memory or from disk; nothing may write into it |
| `mmdhl.PrimeRig(key)`, `mmdhl.PrimeRig(nil,asset)` | the same, decoded now for a spawn about to come: one carrier, or those an asset's published entries name |
| `mmdhl.RigBrief(key)`, `mmdhl.RigBriefForModel(model)` | a brief (`brief=true`): key, asset, model, name, role, version, generator, size, archive and animation profile |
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

While somebody's physics gun holds a character, `MMDHLPhysgunHeld` (networked) says so, and on the server `ent.MMDHLGrabbed` is the
physics body of the ragdoll its beam has hold of ([anatomy.lua](anatomy.lua.md): a light limb that bears her).

## Repeated bodies and NPCs in multiplayer

The server adds one `MMDHLBodyID` value when the existing character lifecycle reports
a new or changed multiplayer `prop_ragdoll`, `npc_citizen` or `npc_combine_s`.
The ragdoll record keeps its original format. NPC records begin with `citizen:`
or `combine:` so another class cannot borrow the binding. Each record carries the creation ID, generation,
body count, model path checksum, full asset ID and full rig key. Names and paths stay
local. The client uses the record only for missing fields on that exact body. A changed
model or generation, conflicting key, explicit empty string or explicit zero body count
invalidates it. Cached parsing stays on the entity. No new scan, timer or request runs.
Older clients keep the existing fields. Without the new record a new client uses those
fields as before. `CarrierRigKey(ent)` and `CarrierBodyCount(ent, fallback)` give the
same verified identity to the editor, collision preview and Active Ragdoll menu.

The NPC class supplies the role when the role field has yet to arrive. A conflicting
or cleared role or an incompatible cached manifest invalidates the fallback. A local
corpse can retain the verified key for a delayed rig request. The arriving manifest
must still match the inherited asset. Only the server's original fields authorize
the binding. The extra record grants no permissions.

On first publication a visible independent body also receives explicit neutral
values for its driver, controller kind, former actor, former generation and taken
flag. Otherwise a client may retain controller values from an earlier occupant
of the same entity index. A new NPC receives the same values. A corpse and the
body of an active ragdoll never go through `AttachNative`, so they also say that
they are shown (`MMDHLNoDraw`). Only absent values are written. A controller
already running keeps its role, a real corpse its donor and a returned NPC the
body it names. One that is hidden at its first publication receives them with
the change that shows it.
Correcting a stale client role to an independent body drops the obsolete donor
on the same character record. No slot history is retained. Unchanged bindings,
single-player games and unrelated entities incur no additional messages.
