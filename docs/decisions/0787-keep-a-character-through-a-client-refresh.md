# 0787. Keep a character through a full client refresh

1 January 2027 UTC · Proposed · Model Hotloader

## Observation

Changing shader families can produce an `EntityRemoved` notification
with `fullUpdate` true, then a transmission notice for the same character
in the same frame. The engine's ordinary `CallOnRemove` callback omits
that flag. Disposing of the native instance at that point also stops
the existing voice and releases the client's face and grip state.

The server actor and the client's character table can both survive this.
Their identity alone cannot establish animation continuity.

## Decision

Use the client removal event with its update flag. Record the owner of
each live native instance and its visual proxy at attachment and transfer.
Keep a pending entry only for an eligible refresh. Require the same
entity, creation ID, generation, asset, model, rig and native binding
before retaining the instance. Recheck before attachment, transfer or
the next render update. A timer for the pending batch also checks a
hidden client that does not draw another frame.

True removal and mismatched ownership retire the previous resources.
An index alone cannot name an actor. Shadow registrations have their
own owner check so an old removal cannot cancel a new character's shadow.
The current shader family still determines which materials and shadows
must be refreshed. The server keeps its existing authority over state,
health, movement and the network identity.

An invalid entity can no longer answer the normal field queries. Retain
its Lua storage only for the lifetime of the attachment. When retiring
the native handle, clear old presentation fields only if that storage
still names the retiring handle. This keeps a later return from using
an already destroyed instance and protects a replacement's own fields.

## Checks

The [refresh fixture](../../tools/tests/hotloader_refresh.lua.md)
exercises both event orders, changed identities, delayed disposal,
transfer and reuse. For game checks, observe the original native handle,
proxy and shadow on each client, including the client that stays in the
other renderer. Inspect sound, expression, water and the final removal
on a real round trip. See [the measurements](../RESEARCH.md).
