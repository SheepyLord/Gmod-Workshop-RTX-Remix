# 0766. Retire unsent actions on rebinding

31 December 2026 UTC. Extends [0765](0765-keep-late-cues-with-their-character.md).

The server can accept a physical contact, receive a model change and
flush its action list in the same tick. Looking the entity up only at
delivery gave the old action the new character's valid selection number.
An older client would get that same action without a number.

Remember the character, mind and binding generation on admission.
Before choosing listeners, discard any entry that no longer has that
owner and release its voice reservation. Test the current engine
binding too, since registration can follow a frame later. Compact the
bounded list once. A head hit that caused the current faint can keep
its physical cue under the new selection of the same character.
The format and per-listener limits remain unchanged.

The reverse problem occurs when a controller outlives its character.
The Physics Gun can keep an exhausted controller attached after a
fatal hit. On restarting Life, honour the saved death while that
controller still reports the body dead. A fresh live controller can
revive an ordinary independent ragdoll. An explicit terminal selection
keeps the stronger rule in [0751](0751-character-state-and-recovery.md).

[Character state tests](../../tools/tests/test_character_state.py.md)
exercise both client formats, replacement between admission and delivery,
both layer switches and a later fresh controller.
