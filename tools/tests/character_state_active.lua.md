# Active carrier scenes

The property admission fixture changes ownership, tool permission,
requester eligibility, generation, selection, actor, mind, activation and
entity lifetime during damage resolution. It also checks early rejection
and an ordinary server takeover without a requesting player.

Controller health scenes cover Put down and Stand, a new host maximum,
invulnerability, binding changes and validated save data. A separate case
checks failed, denied and successful Active-only revival, then an ordinary
fatal hit while held with Life disabled.

An independent carrier held at the chest receives each rest choice followed by
Put down. The fixture checks the physics body and controller registry after release.
The same action must preserve a freeze. An assisted turn from rest must not issue
a fresh Life landing.

The [Python runner](test_character_state.py.md) adds the scenes to the
[Active harness](hotloader_active_harness.lua.md) in memory. The fixture
simulates a resting NPC, a saturated controller, restraint and release,
rejected, failed and repeated damage callbacks, disabled control, genuine game
death and removal. A forearm grip keeps its selected part through a faint
in both drive modes. An NPC waiting after controller shutdown returns only
after the pin is released and the floor is near.
Woken with the engine off, it can be hit on the way up. It drops, waits with its own
hooks and gets up at the next request. Switching the engine on during the blend leaves
one owner, and a body the engine cannot fit keeps the waiting hooks without counting a
hit twice. The refusal table calls `Wake` for passive, dying, dead, spent, lifeless and
doomed actors, with an ordinary and a freshly spawned lifeless one as controls. Further
cases run a hit against a retired physics handle that throws when compared, and the
health modifier before the character, before a second binding and for another asset.
The takeover fixture models a pending fatal decision and checks that it
is resolved before the controller can create a new balancing agent.
Each success prints a pass marker. An assertion failure
returns a nonzero exit. All entities and settings stay in the fake game.
