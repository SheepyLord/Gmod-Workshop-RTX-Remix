# 0539. Imported characters are heard: their bodies, their steps, their voices

- **Status** Accepted 2026-12-24, in the round "alive", with
  [0538](0538-the-packages-sounds-are-a-part-of-their-own.md). How loud a breath is and where it comes from:
  [0569](0569-breath-is-heard-close-by-only.md).
- **Scope** The Model Hotloader's `mmdhl/life_sound.lua` and the voices' table in `nlsounds`. Package only. When a
  character makes which sound is the life layer's ([0531](0531-life-and-feelings-of-imported-characters.md)).

## Context

- The game plays one of a dozen flesh thuds for a ragdoll's fall, from the world at the place of the body that struck,
  the same for a hand and a chest. A ragdoll that falls into water makes no sound at all. A citizen or a soldier cries
  and dies with a voice of Half-Life 2, whoever is drawn in its place.
- By the game's default a killed NPC leaves its body on each player's computer alone: the server never hears of the
  commonest fall.
- The author's add-on for body sounds worked for every ragdoll and was never measured against the game's own loudness.

## Decision

1. **Who has the body weighs it, each game plays.** One `PhysicsCollide` callback a body, and its first test, one look
   at the speed, ends nearly every contact (70 units a second; the feet of a body that the active ragdolls' engine
   moves count from 22). What a tick brought is weighed at its end: the three heaviest strokes of different limbs
   count. For the bodies the server has, they go out in one unreliable message without file names. A corpse that only
   one game has is weighed in that game by the same code and heard at once. The takes, skin or cloth, loudness and
   pitch are each player's.
2. **Every fall sounds once.** The game's flesh thud is silenced where one of these bodies struck in the last second
   (within one unit). What the ground itself answers (a board's knock) stays the game's, and so does a flesh sound
   that names the ragdoll: somebody else's add-on made it. What meets water is RTX Water's while it is on. The law of
   loudness was set beside the game's thuds in the engine's own recorded mix.
3. **A voice belongs to the character**, not to a carrier. The voice and the skin a player chose in the author's
   add-ons are taken over when the character is first met (of several copies the one used last).
4. **The game's speech is silenced for whoever has a voice of their own**: a citizen's files and the sentences of
   soldiers and metrocops, pain and death included. The life layer hears that something was said and may answer with a
   sound of the character's. Whose voice is off keeps the game's lines.
5. **Sounds and feeling are apart.** The setting for body sounds, or a missing archive, ends the sounds alone; the
   life layer still hears of every landing.
6. **A guest without the sounds loses nothing**: while one plays on a server, the game's sounds stay.
7. **No voice was cloned.** Thirty women's voices and ten men's were designed from descriptions. Nothing made from
   recordings of people is in the package, nor any third-party pack. Breaths and the last breath are air without a
   tone. What a transcriber read as anything but its moment, and every voiced panting, was left out.

## Consequences

- Nothing runs without such a body: no callback, hook or timer.
- Steps stay the game's for shoes. Heels (found by the foot's own shape; 10 of 24 characters looked at wear them) and
  bare feet replace them on each player's game.
- A body the active ragdolls' engine moves has steps where its feet come down.
- Whether a body is clothed or bare is the player's choice, clothed until then: no cheap, sure answer was found.
- A dead player's body is taken by its class. That the engine reports its contacts is inferred from an NPC's corpse,
  where it was seen. Several players were tested in the harness only.
