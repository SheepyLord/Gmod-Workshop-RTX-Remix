# 0781. Recheck character permissions after damage callbacks

31 December 2026 UTC · Package only

## Why

The [character menu](0752-one-menu-for-the-selected-character.md) checks
the target and the player's permission when a request arrives. Completing
a previously accepted hit can then notify another add-on synchronously.
That listener can change the owner or deny tool access while the character
still has the same generation, selection and health owner.

## Decision

Check Life requests before resolving pending injury. After resolution,
require the same target and accepted selection and repeat the current
requester and editing checks, including those on a linked NPC. Let the
accepted injury stand even if the subsequent menu request is refused.

Before a controller takeover, remember the generation, actor and mind. A
player's Stand up request also keeps the selected token. After the injury
callbacks, require the same binding and an enabled controller. Check the
player and the available property action again before creating an agent.
Trusted server takeovers without a requesting player still follow their
existing physical and lifetime checks.

This adds no recurring checks or network fields. The
[character state tests](../../tools/tests/test_character_state.py.md) change
permissions, actor identity and controller availability during resolution
and cover unchanged and initially denied requests.
