# 0560. The menus show one entry of a character in a size

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The Model Hotloader's Lua (`actors.lua`, `carrier.lua`). Package only.

## Context

- An imported character is compiled into a carrier for each role, voice, size and ragdoll physics. Every carrier that
  was spawned from the library has an entry of its own in Sandbox's NPC tab or in the player-model selector, under the
  character's name. An entry gave way only to one of a newer rig generator.
- The anatomical joint ranges are on by default now ([0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md)),
  so every character used before gets a second carrier at its next spawn: the same name twice, and the older entry
  leaves a corpse without the ranges. A test library held up to five carriers of one character in one size.

## Decision

1. **Of carriers that differ only in their ragdoll's physics (the same character, role, voice and size) the menus show
   the one prepared last.** The time is that of `names/rigs/<key>.json`, which the native module writes at each spawn or
   fit; so a setting switched back shows the earlier carrier again.
2. **Other sizes stay listed**, as before, and a newer rig generator's still replaces an older one's in any size.
3. **The server keeps every carrier registered**: saves, dupes and players who chose an earlier one keep it.
4. A guest's computer prepares no carriers. There the one the server sent last is shown.
5. The kept briefs ([0515](0515-saved-carriers-are-read-at-their-first-use.md)) have the size, and their file has version 2:
   the first map after the update reads each saved carrier once.

## Consequences

- One icon for a character where up to four stood (a map's start registers the newest four of a group).
- Two carriers of a size with other parts left out of the collision shapes count as one for the menus; the editor's
  saved profile still decides what the next spawn is made of.
- Tests: `server_one_of_a_size` and `client_one_of_a_size` in `tools/tests/mmd_lazy_load_harness.lua`; both fail with the
  earlier code.
