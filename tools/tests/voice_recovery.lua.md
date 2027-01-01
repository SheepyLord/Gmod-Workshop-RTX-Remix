# Voice recovery scenarios

This LuaJIT harness loads the actual picker, recording tables, body adapter, Life model,
server logic and client voice logic in separate realms. Moment IDs and the state-event
mapping used by the server come from the shared Life source. The game bindings, sound device and
client-server transport are simulated. The tests
establish decisions and API calls. They do not measure sound arriving at a speaker.

Run all scenarios through [the Python test](test_voice_recovery.py.md), or pass the scenario,
the Hotloader Lua directory containing `life.lua`, and the sound Lua directory containing
`pick.lua` to `luajit tools/tests/voice_recovery.lua` on the hidden desktop. A successful
run prints `PASS` and a check count. A failed run exits nonzero. No persistent writes.

| Scenario | What it checks |
|---|---|
| airway | Covered, sleeping, manually passive and terminal states. A pressure change softens breath without changing its clock. |
| breach | A dry mouth can receive an early recovery event. A late event or a change in binding, pressure or coverage cannot start a stale gasp. |
| reclaim | A stolen patch, a fade on mute, pitch-adjusted cleanup and reuse of a checked secondary voice script. |
| stock | Both hook orders, unknown speech, soldiers, metrocops, custom NPCs, players, an unavailable clip and an incomplete guest |
| replacement | Reliable numeric message, exact fallback after several types of failure, no double playback on damage and stock sound in either order, permission to mute |
| transit | A stock sound between selection and flush, two listeners, success and failed starts, unavailable guest and denied send. The real wire retains impact, hand, stage and other actors' events. |
| unassigned | Silent local corpses, exact-path voice and skin migration, explicit silence |
| duration | The pitch-adjusted end of the recording and its lip track, including the critical injury level in each mix |
| priority, interruption | Interaction under pressure, retaining the previous sound and channel count on failed or muted requests |
| aliases | Delayed strain after 16,000 seeded hits. Two actors sharing a voice, the last item in a shuffled bag, an absent cue, a singleton, a fully aliased pool and actor collection. |
| resize | Reduce five simultaneous voices to one, preserve the focused actor, admit a direct hit and grow without replaying evicted sounds. The active count matches the setting. |
| live_rates | Changing an active timer from 1 to 200 percent updates the server, listener and client-only clocks without moving physical deadlines. Each crowd denial has one reason. |
| repeat, cadence | Seeded repeated cues, the independent idle and reaction rates including zero and the upper endpoint, per-listener rest and the crowd slider |
| mix | Per-event volume and Source level, all category sliders, displaced air and the unchanged breathing defaults |
| nonverbal | Two full playback rotations per actor and injury category plus voiced exertion, with versioned probes and full mouth tracks |
| winded | Distinguish voiced effort from unconscious, unvoiced and idle breathing |
| old_banks | A previous release's mounted recordings do not advertise voice support or suppress original game lines |
| selection | No voice, identity changes, original lip motion and independent preview volume |
| lost_patch | Reuse only a verified live pain patch. A stopped channel retries or replays the original exactly once, including after an ordinary unconfirmed emission. |
| audible_breath | A muted or speaking character yields to the nearest audible one. The selected actor alone gets a native breath-clock query. |
| lip_failures | Native exceptions, explicit rejections or an error result leave the sound intact and clear the lip deadline |
| handover | An NPC's life goes on in a body while it speaks, with the fields `life_client.lua` carries over. The voice goes on while it is heard. Removing the NPC, a smaller budget or a more urgent cry ends the clip, lips and breathing pause of the body too. |
| solo_sleeper | Alone with a half closed chest, a sleeper is chosen exactly when the stroke it would play is over the audible floor, across both breath sliders. |
| visible_body | An offer whose NPC is unknown to the client, removed or replaced still plays the body's own voice and lips. The line of the game names the NPC only when it is the same one. Another entity under the body's number gets neither. |

The priority scenario loads the sound bank's real range function and
checks the actual playback call at five occupied channels. The reference
is the same performance alone. It also checks the matching level, lip
duration, bystander priority, distant hums and a live budget reduction.

The replacement scenario also checks that a cooldown does not consume a
take, failed transmission releases social timing, and a covered airway
prevents reuse of dry speech.

The airway case checks the sleeping breath gain at rest, four degrees of
restriction and release. It also checks a quiet forward-facing reference
stroke against the observed Source mixer threshold. This is a numerical
regression case. An in-game meter and listening pass cover actual playback.
The audible-breath case checks that a closer sleeping actor at 20 percent
idle volume leaves the slot to an audible character breathing after effort.
