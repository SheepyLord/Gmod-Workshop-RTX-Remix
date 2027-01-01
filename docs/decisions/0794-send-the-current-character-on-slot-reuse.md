# 0794. Send the identity and current role of a reused character

1 January 2027 UTC · Proposed · Model Hotloader

## Two different symptoms

A listen host and a guest received the same newly spawned citizen in a
two-player Sandbox game. The model, creation ID and generation reached
both. The host had no asset, rig, role or body count. It could neither
draw the character nor open the menu. A full client update restored the
missing fields and made that same citizen visible.

In another trial the game reused a temporary body's index for an
independent ragdoll. The guest received the new creation ID and generation
but still reported the old controller, NPC role and former generation.
The server and the other client both reported a loose ragdoll. A renderer
round trip brought the guest back into agreement. Sending just the
current neutral values on a second occurrence also corrected the guest,
without replacing its native instance.

## Decision

Extend the [multiplayer identity record](0616-repeat-ragdoll-identity.md)
to the supported citizen and Combine classes. Tag their records by role.
Leave the ragdoll format in place. Pair the model checksum and keys with
the creation ID, generation and body count. A conflicting supplied value
or deliberate clear disqualifies the fallback. Recover a missing rig key
on a client-created corpse through the same lookup. An older face helper
may have only the networked key and a list of morphs. Preserve its flex
weights and scale, checking any identity fields it supplies. The current
resolver still requires a complete match when a manifest is available.

On first publication, give a new actor explicit neutral values where an
omitted role could otherwise come from a previous occupant. Preserve
genuine controller state and the relationship to an original NPC, including
the donor of a real corpse. A later correction that identifies a truly
independent ragdoll also retires the old source from the client record.

The record assists discovery. Only the server grants control. These are
binding changes in multiplayer, with no new periodic search, timer,
per-frame network request or permission grant. Earlier clients can still
read the individual fields. A new client with an older server can encounter
the original omission.

## Checks

Exercise the registered entity, visual instance, shadow and menu on both
clients before either switches shader families. Include repeated citizens,
a Combine, temporary bodies, a newly driven dummy, a genuine corpse,
a different generation at the same index and a return to the NPC.
An unchanged actor should cause no additional publication.
