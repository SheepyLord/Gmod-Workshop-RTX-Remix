# 0533. Active ragdolls: a character's own muscles where the engine has no word

- **Status** Accepted 2026-12-24, in the round "alive". The feature was off by default and not announced then; it is on by default since [0578](0578-the-dynamic-active-ragdoll-is-on-by-default.md).
- **Scope** The Model Hotloader's `mmdhl/active_muscles.lua` and `active_acts.lua` (new) with the other `active*.lua`,
  the engine module `nldelirium` 0.7.0. Package only. Extends
  [0310](0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md) and
  [0321](0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md).

## Context

The engine stands, steps and falls well. Carried by the physics gun, lying and dying it had nothing to say: a
character hung like a statue, lay like a corpse, and at death all of it let go in one tick. And it was solved at full
cost all the while.

## Decision

1. **In those three states the game's own physics has the body**, and whenever a tie, a tool or exhaustion holds it.
   The engine leaves it out of its steps (`Pause`), and `active_muscles.lua` moves the limbs: a director says where a
   hand or foot is to be, muscles with a limited strength turn the joints there.
2. **Nothing is moved from nowhere.** Every push on a bone is answered on what it hangs on; a test adds up momentum
   and turn. The trunk of one that lies is never driven (the user's word of 2026-12-03). What it does is drawn by lot,
   never a loop.
3. **Back to the engine the body gets a fresh agent as it is**, before a get-up too. A get-up runs on the character's
   own clock (`GetUpPace`) and is followed within 0.08 s instead of one tick (followed more closely the body jerked
   against the floor its hands and knees touch; the trail is drawn in once it stands), and it takes the body up no
   faster than bodies rise.
4. **The neck of a body that hangs bears its head's weight** about the top of the neck, and the chest bears that; its
   goal stays 9 degrees short of the end of its range. Held by a hand, the arm between the beam and the chest gets a
   twentieth of the grip's inertia: a collarbone has next to none of its own and whirled in its joints.
5. **A moved body's elbows are hinges** (12 degrees about the forearm's length), whatever range the anatomical joints
   give a spawn; the physics editor takes the feature's ranges off again before it saves.
6. **Every way out of a hold ends the muscles itself**, and the tick watches that nobody hangs from nothing. Hooks of
   other add-ons run apart, and a way out that fails itself strikes the body off: its character is seen and solid
   again.
7. **Whoever dies in the beam dies there**: it hangs from the same point while its strength goes, a second at most or
   until the trigger is let go of, and only then the game's gun has the corpse, by the trunk.
8. **A character that is itself again is as calm as it was.** An NPC that a hit made alert while it waited turned 20
   to 140 degrees in a fifth of a second at every hand-back; one that stood calm and has no enemy is calm again before
   it may move.
9. **A slider for the struggle in the beam**; 0 is a character that only hangs.

## Consequences

- Per second of a scene the server's work is under two fifths of before (38 % at 120 ticks, 37 % at 66; offline, the
  same dice).
- The engine's source is not changed further: both functions are the module's own. With an older module the Lua does
  without them.
- The first spawn of each character with the switch on builds its model once more, in the background; for a character
  from the NPC tab that is asked for when a player is near (the server loads its model first), and until it is there
  its own model does.

## Alternatives considered

- **Stepping the engine on every second tick**: it saves only 30 to 40 %, because the engine divides a step by its
  length anyway.
