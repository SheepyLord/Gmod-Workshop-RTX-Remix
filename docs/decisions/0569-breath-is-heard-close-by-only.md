# 0569. Breath is heard close by only

- **Status** Accepted 2026-12-24, in the round "alive": the user's "The breathing sound sounds way too loud."
- **Scope** `mmdhl/life_sound.lua` (`mmdhl.lifeVoices.Breathe`), `mmdhl/life_voice.lua`, the tables of `nlsounds`.
  Package only. Extends [0539](0539-imported-characters-are-heard.md).

## Context

- A breath was played on the character's entity, whose sounds lie at its feet: at 75 cm from the mouth it arrived at
  -33 LUFS in the engine's own mix, 7 dB above a footstep, 60 to 80 times a minute for the 26 seconds an effort takes
  to leave the chest.
- In first person one's own character is always the nearest: its breath was heard without end.
- The calm recordings had been raised by 25 to 35 dB, and with them their room.

## Decision

1. **A breath sounds at the mouth, by the ear's distance to it**: at ease nothing past 60 cm, getting one's breath
   back nothing past 2.5 m, hurt or dying nothing past 1.6 m. At the mouth -55, -39 and -45 LUFS; a step is -40.
2. **What one hears of an effort fades within ten seconds**, whatever the chest still does.
3. **One person at a time**, and one's own character is not heard from its own eyes.
4. The slider stays at 45 %; 100 % is seven decibels more, about what everybody got before.
5. **Nothing that repeats by itself** (breath, strain, shiver, hum, sigh, steps on glass) may be louder at a metre
   than about a footstep.
6. The table of loudness is tested against the list it is made from.

## Consequences

- Most of the time nobody hears anybody breathe; it is a thing one finds by leaning in. Whoever wants more has the
  slider and the visible chest, which are apart from each other.
