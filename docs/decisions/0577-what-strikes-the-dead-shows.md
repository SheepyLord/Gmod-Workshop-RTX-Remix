# 0577. What strikes the dead shows, and is heard

- **Status** Accepted 2026-12-24: the user's "ragdoll could still react minorly after dead if they take further
  damage. (like hitting them could still make expression change and some sound by pushing air through from physics)".
- **Scope** The Model Hotloader's `mmdhl/life_last.lua`, `life_server.lua`, `life_client.lua`, `life_voice.lua`, its
  natives and the part `sounds`. Package only. Extends [0564](0564-the-last-moments-and-what-is-left-of-a-body.md) and
  [0566](0566-a-breath-one-can-see-and-a-body-that-is-no-doll.md).

## Context

Every link was there, and nobody could have seen it: a rifle bullet moved mouth and brow by a twentieth of an iris,
eyes that were shut showed nothing, a limb went a few centimetres on a heavy body, and there was no sound.

The part that a hit struck was taken from the nearest joint, and the collarbone is an arm's: of shots at the chest of
somebody standing 12 in 100 were known as the chest, of shots at the belly 26. No air was pressed out, the hand went
to the wrong place, the face did less.

## Decision

1. **The answer goes by the blow and the slider**, not by what the body's weight lets through, for as long as the body
   lies there; what a limb gives sinks to two fifths when its nerves are gone. The user's "minorly" stays the measure:
   arms and legs were made stronger, head and trunk were not.
2. **The lungs of somebody without a will have a filling.** A blow on chest or belly takes 35 to 70 % of what is
   there, a foot half, a fall up to 55 %, a head a tenth, a limb nothing. It comes back within seconds, less for the
   dead, little after three minutes. Under water it is bubbles.
3. **It is air, no voice**: a short soft breath, a harder one at a hard blow, a slow sigh under a foot, a puff when
   somebody comes down. Three metres away a pistol's hit gives -32 LUFS, the hardest blow -26, a step -38.
4. **Face and body answer at once, the air a quarter of a second after the last hit of a volley** (0.3 s after a hard
   one): begun with the shot it is covered by it and nobody hears it. A volley is one breath, and it counts from where
   the body lay before its first bullet.
5. **Where a bullet struck is told by the game's own trace** along it, against that body alone, and where that says
   nothing by the nearest limb, from joint to joint and as thick as it is there; never by the nearest joint. This
   layer's word counts before the active ragdoll's. Nobody far away costs a trace.
6. **Others hear of it** by the hook `MMDHLLifeBlow(ent, stage, kind, part, s, dir, air, left)`.
7. **A slider**: `mmdhl_life_reactions`, 0 to 200 percent. It was a switch.

## Consequences

- On 3,334 shots at the surface of a body that stands, lies on its back or on its side the chest is known in 99 of
  100, the belly in 90 to 93, the head in 93 to 98 (offline, by the limbs alone). In the game, with a player's own
  aim, the trace told it right 7 of 7 and 17 of 17 times.
- Nine moments more for every voice in the part `sounds`, five to seven takes each
  ([0538](0538-the-packages-sounds-are-a-part-of-their-own.md)).
