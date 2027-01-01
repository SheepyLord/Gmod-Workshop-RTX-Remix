# hotloader_body_sound_harness.lua

Runs both halves of the Model Hotloader's body sounds (`mmdhl/life_sound.lua`) under LuaJIT with the game's API stubbed: a server and a client in
environments of their own, joined by one wire that checks every number's bits and that each message is read to its end.

Usage: `luajit tools/tests/hotloader_body_sound_harness.lua <scenario> <lua/mmdhl folder>`

| Scenario | It checks that |
|---|---|
| `surfaces` | every surface of the game has a ground, words in unknown names count, silent ones stay silent |
| `contact` | a quiet stationary contact costs no engine calls. A hard contact reports closing speed. Also covers self, brush, silent and wet contacts. |
| `closing` | contact relative to a moving support, common landing measurement and gameplay with audio off |
| `drag` | moving floor, reversal, hysteresis, freeze, invalid force and a new material |
| `fallback` | one numeric original offer, channel denial, unavailable bank and an early game effect |
| `two_listeners` | independent levels, loss and recovery of a scrape, stale creation and binding checks |
| `muted_slide` | with the listener's slider at 0 neither our loop nor the scrape of the game plays, also where ours had no channel, where the engine's began first and for a corpse of this game alone; the slide is heard again when the slider goes up |
| `entry` | successful water audio, expired ownership, cancellation on actor removal |
| `stop_breath` | one actual release of an interrupted stroke and blocked dry breath |
| `choose` | of a body that lands flat three limbs are heard, the heaviest first, in one message; what is too soon is left out; nothing is kept |
| `mute` | matching thuds within one unit of an admitted impact, thirty simultaneous landings, unrelated effects and missing listeners |
| `slide` | a loop is told when it starts, changes, and ends; not asleep, not far away; ten bodies share the turns |
| `steps` | the physical-sound hook leaves stock speech to the Life server, including sentences. Active feet, heels and bare feet still work |
| `splash` | a body that falls into water is heard once, at the surface, unless RTX Water says it itself |
| `rest` | no hook, timer or callback without a body or without the life layer; the setting, or a missing archive, ends the sounds alone: a landing still reaches Life and the body's own hook leaves speech untouched |
| `client` | which file at which loudness; never the same take twice; the weight under a hard fall; skin or cloth; one loop a body, kept over a stop; at most two first plays in a frame; both feet on the ground under her handed over ahead and heard first; shallow water left to RTX Water; a server that does not know the Hotloader |
| `corpse` | a corpse that only this game has, or a dead player's body, is weighed and heard here, its thud silenced, its fall into water heard; the setting reaches it while it lies there; nothing goes over the net and nothing stays |
| `voices` | the voices' table with and without archives. A new path can inherit the latest automatic assignment |

Prints `PASS <scenario>`; a failed check raises `FAIL <scenario>: <why>` (exit code 1). Writes no file.

The earlier stock-speech assertions muted a line even with a mock that played nothing.
[Voice recovery](voice_recovery.lua.md) checks successful replacement and failed-start
fallback using the real decision hook and picker in both realms.

The client and breath scenarios cover quiet nearby limb contacts, voice continuity when a character changes bodies, and breath samples that fit a short stroke. Nothing is played through an audio device.

The handoff scenarios cover every server body role, immediate disconnection
and reacquisition, stale contact origins, unowned bodies, rejected footsteps,
actual slide lifetimes, third-party paths and late guest admission. The inactive
scrape expectation reflects that the game should keep an unreplaced scrape.
The active slide case still requires suppression. The network stub passes the
actual bit count to support both packet sizes.

A body still marked driven must have permission to step at contact time.

The closing case uses the actual landing module for an angular impact at both sound settings. It also checks a retired index before the live torso.
