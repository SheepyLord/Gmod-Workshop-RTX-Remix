# Shared sound selection

The sound add-on includes this module in the client and server Lua realms.
Call `NLSounds.Pick(name, strength, dice)` for a physical effect or use
`NLSounds.Voices.Clip(id, moment, dice)` for a voice. Missing groups return
no selection. The caller decides whether to keep a stock sound.

The lookup reads the generated bank and voice tables. It caches the choices
for a requested group. `Voices.Dice(id, moment, actor)` combines a rotation
for that group with one weakly held last path per actor. Separate cue names
which share a recording should not play it twice in succession when another
take is available. Lookup does not start playback, change settings or write
files. The in-game module does not have a process exit code.

The selector uses separate map-seeded streams for the voice shuffle and
physical effects. `NLSounds.Variation()` returns a fraction in [0, 1) for
effects and local details. A transmitted take number still selects the same
file directly. Neither stream advances Lua's global generator.
