# 0790. Stop a takeover on pending removal

1 January 2027 UTC · Proposed · Character control

## Observation

On the public game a disposable NPC or its temporary body could still
pass `IsValid` with `IsMarkedForDeletion()` already true. All eleven
removal tests through the takeover vote, spawn, activation, prop
protection and appearance transfer reached the takeover notification.
When a test removed only the temporary body, the original NPC could
disappear with it. Two removals during drive setup also reached that
notification.

## Decision

Extend the [existing ownership checks](0780-keep-the-npc-link-through-spawn-hooks.md).
Check both the NPC and the body after operations that can run external
callbacks and before giving up control of the NPC. Treat an entity already
queued for removal as unavailable for a new action. Release any provisional
controller owned by this attempt. Avoid a second removal request and
leave unrelated owners alone.

This distinction also applies to a state choice on a linked body. A live
body cannot act for a departing NPC. Check the current pair when taking
a new action and after the last permission callback. An injury already
approved for the previous owner still follows the normal handoff rules.

The [controller tests](../../tools/tests/character_control.lua.md) keep a
removed entity valid until the next tick. A legacy provider without the
pending-removal query keeps its existing validity check. No new per-frame
poll or network field is needed.
