# 0575. Characters are left out of another add-on's list of what is hidden far off

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The Model Hotloader's `mmdhl/seen.lua`, on the client. Package only.

## Context

Draconic Base (Workshop 1847505933) keeps a list on the client and hides whoever is on it when the line from it to the
player's belly meets the world, farther than 447 units away, and beyond 4,470 units always. A second add-on
(3489442808) puts most ragdolls on that list. An enemy is an NPC until it is hit, and then its body is a ragdoll: shot
from behind a parapet or out of a vehicle it could be gone until it had got up again. In the open this hid nobody (0
of some 4,000 pictures), so it is not the cause of the invisible enemies
([0562](0562-what-one-sees-of-a-character-never-jumps.md)).

## Decision

1. **Characters of the Model Hotloader are taken off that list** with the function that add-on has for it. Nothing of
   theirs is changed; the game's own ragdolls and all else stay on it.
2. **Before each picture is prepared**, and so after every `Think`: when the list's length has changed, when a
   character is set up and four times a second.
3. **`mmdhl_keep_drawn`** (a client's setting, 1): at 0 characters are hidden like everything else. It has no row on a
   page.
4. Without that add-on nothing is looked at but one global name.

## Consequences

- A character far off costs what it costs to draw.
- Proven by a test that plays their code, not by a picture from the game. Another culling add-on with a list of its
  own needs the same again.

## Alternatives considered

- **Not heeding any hide that happens far from the player**: it would show whom somebody hides on purpose. **Setting
  them visible in each frame**: a fight that never ends.
