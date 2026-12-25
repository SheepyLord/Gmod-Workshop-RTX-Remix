# life_eeer.lua

[Life and feelings](life.lua.md) beside the Workshop's Enhanced Entity Animation and Expression Response (EEER, item 3667904171, the same
author's). Every character the layer owns (`Life.Owns`) is left alone by it, everybody else stays its. Server only, and nothing at all
where EEER is not.

- An EEER that asks by itself says so with the global `RPE_ASKS_OWNER` (1 or more): then nothing here touches it.
- For one that does not, `E.Wrap()` puts the question before the functions and the three damage hooks through which it touches an entity.
  A function is wrapped once, told by the file it comes from, so the wrappers of the Dynamic Active Ragdoll
  ([active_eeer.lua](active_eeer.lua.md)), which are renewed every two seconds, and these never pile up. `E.Unwrap()` gives EEER its own
  back when the layer is switched off. EEER's code and files are not changed.
- When a character becomes the layer's, what EEER had on it goes, once, by EEER's own clean-up; a ragdoll EEER never had is not
  touched (the clean-up writes a lift of its own). When the layer lets it go, EEER is told of it again.
- While the layer is switched off, only EEER's setter of expressions is listened to. Switched on again, a shape EEER still holds goes
  back to what it was before; one somebody posed meanwhile stays, and so do bones.
- What concerns a player as a player stays EEER's: the death camera, the corpse of their own, steering it.
- `EEERInjuryVoiceShouldPlay` (the Workshop's voice add-on) is answered with `false` for owned characters.
- **Once**, at the first start beside it, the few settings somebody had changed there that have a like here are taken over (how well a ragdoll
  floats, what it weighs, how long the active ragdoll shows pain), unless the like was changed already;
  `data/mmd_hotloader/life_eeer.json` records it. What comes after a deadly hit
  (`E.LIKE_AFTER`: random twitches, running on, head shots, passive hits; ADR 0564) is asked for once more by itself: whoever had
  switched one off there finds it off here.
