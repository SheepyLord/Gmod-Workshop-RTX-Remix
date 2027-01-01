# life.lua

When both peers support `MMDHL.LifeEpisode1`, a client opts into events
with a 23-bit counter. Older peers continue to use the original event format.

`MMDHLLifeBlow` reports the strongest compression in a volley. The reserve
keeps any intervening loss of air and the listener hears a single release.

The host sets `mmdhl_life_head_faint` from 0 to 100 percent, initially 15.
`Life.Selection(ent)` reads the server's accepted state and selection token.
One additional NW2 integer changes with binding or state. The original seven
presentation states, four public stages and event widths are unchanged.
The `passive` field covers a reversible damage threshold as well as a menu
selection. `manualPassive` records only the explicit choice.
See [state controls](life_rest.lua.md).

Life and feelings of Model Hotloader characters
(ADR 0531): they breathe, blink, look at things and
people, feel what happens to them and have a voice. It does for this add-on's characters what Enhanced Entity Animation and Expression
Response (EEER, Workshop item 3667904171, the same author's) does for the game's own models. Behaviour, numbers the author had tuned
and the settings' meaning come from there; the code is written anew for these characters and shares no file with it. **On by default.**
Both realms: the add-on's autorun sends it to clients and includes it after [active.lua](active.lua.md).

## How the parts fit

| File | What | Where |
|---|---|---|
| [life_model.lua](life_model.lua.md) | The mind: what happened becomes feelings that rise and fade, looks, small acts, when she may speak. Arithmetic only | both |
| [life_body.lua](life_body.lua.md) | What a ragdoll's muscles want: poses as joint angles. Arithmetic only | both |
| [life_last.lua](life_last.lua.md) | The last moments and what is left of her afterwards: stages, twitches, reflexes. Arithmetic only | both |
| `life.lua` | Settings, who is served, whose a character is, what goes over the net | both |
| [life_drown.lua](life_drown.lua.md) | Under water: air, waves of fighting for it, the last gulp, coming back. Arithmetic only | both |
| [life_strain.lua](life_strain.lua.md) | Joint resistance, its exposure over time and the affected side | server |
| [life_burden.lua](life_burden.lua.md) | What bears on a ragdoll: somebody who stands on her, a crate | server |
| [life_pairs.lua](life_pairs.lua.md) | Shared contact, arm ownership and brief support | server |
| [life_server.lua](life_server.lua.md) | The facts (hits, noises, hands, water, people), the minds, what is told to clients | server |
| [life_client.lua](life_client.lua.md) | Feelings, looks and events to the natives, which draw them | client |
| [life_voice.lua](life_voice.lua.md) | Whose voice says what, lips, breaths one hears | client |
| [life_eeer.lua](life_eeer.lua.md) | Peace with the Workshop's EEER | server |
| [life_ui.lua](life_ui.lua.md) | The settings tab and the right-click menu | client |

Facts, not faces, go over the net: the server says "hit, in the left arm, from there, this hard" and "her pain is 0.6", and each
client's natives (`source/mmdhl/native/life.cpp`) make breath, blinks, looks, faces, hands and lips of it. No Lua of the layer runs
once a frame.

## Settings

`Life.SETTINGS` contains the host's replicated controls. `Life.CLIENT_SETTINGS` contains the controls local to each listener.
Read a number by its short name with `Life.Number('weight')`. The master switch has the empty short name. In the console,
use `mmdhl_life` or prefix a short name with `mmdhl_life_`.

The files `data/mmd_hotloader/life_server.json` and `life_client.json` store changed values only. Version 2 stores the
number 1 as one percent. In earlier files, `breath` and `reactions` were switches. Reading a 1 for either of those
switches gives 100 percent, while 0 stays off. Reading a file alone does not rewrite it. The next edit includes the
version and preserves other keys. Restoring every setting to its default removes the empty file. Invalid or newer
records stay untouched. The [EEER adapter](life_eeer.lua.md) handles one-time transfers separately.

### Host controls

| Short name | Default | Meaning |
|---|---|---|
| Master, `npcs`, `ragdolls`, `players`, `corpses` | All on | Select who Life controls. |
| `ragdoll_state` | 2 | Newly spawned library bodies start awake (0), asleep (1) or lifeless (2). Saved states take priority. |
| `feeling`, `lasting`, `lively` | 100% each | Strength and duration of feelings, plus unprompted movement. |
| `muscles`, `guns` | On | Muscles use dynamic joints. A pointed gun can frighten a character. |
| `dying`, `out` | 45 s, 35 s | Approximate conscious and involuntary durations. Their separate maxima are 180 and 120 seconds. |
| `twitch`, `reactions` | 100% each | Automatic pulses (0–150%) and responses to contact (0–200%). |
| `mortal` | 100 | Damage that kills an awake library ragdoll. Zero prevents this cause of death. |
| `passive_after`, `passive_cap` | 0, 10 | Optional cumulative damage that ends voluntary action, and the most each hit contributes. Zero threshold keeps ordinary stages. |
| `guard_wound`, `grip`, `organic`, `run_on`, `headshot`, `death_stiff` | On | Wound protection, finger reactions, subtle movement, continued steps, headshot response and brief tension. |
| `death_motion`, `reflex` | Off | Stumbling during a supported fall and occasional resting muscle contractions. |
| `quiet_chance`, `quiet_strength` | 20%, 75% | Probability and movement strength of quieter sequences. |
| `seed` | 0 | Random unless a fixed comparison seed is supplied for new characters. |
| `moving_budget`, `passive_budget`, `nerve_budget` | 6, 4, 4 | Nested limits for stages 2–4. Each accepts 1–20. The menu shows the effective limits after nesting. |
| `composure` | 50% | How much anger masks hostile NPCs’ pain, fear and sadness. This affects expression only. |
| `hit_refresh`, `hit_extend` | 600, 1500 ms | Repeat-hit interval and maximum extension of an expression. |
| `passive_face` | On | Contact-driven facial motion after voluntary action stops. Body movement and displaced air stay independent. |
| `passive_eyes` | 1 | Off (0), natural (1), up (2), freeze (3), neutral (4), random (5) or closed (6). |
| `passive_open`, `passive_up`, `passive_settle` | 0%, 35%, 2500 ms | Minimum lid opening, upward gaze and settling time. |
| `passive_roll`, `passive_hold` | 65%, 2000 ms | Eye displacement after impact and hold time. |
| `passive_mouth_min`, `passive_mouth_max` | 50%, 95% | Jaw movement for a light or heavy impact. Gravity, speech and displaced air remain separate. |
| `drown`, `drown_hold`, `drown_back` | On, 15 s, 30 s | Drowning, approximate breath hold and the revival window. |
| `float`, `weight` | 100% each | Buoyancy and body weight relative to a body of that size. |
| `stock_speech`, `stock_injury` | 0, 1 | Keep originals (0), replace eligible sounds when possible (1) or mute recognized cues (2). |
| `idle_frequency`, `reaction_frequency`, `idle_crowd` | 100%, 100%, 3 | Unprompted and recurring sounds and the nearby awake limit for idle voices. Zero crowd limit removes that check. |
| `body_sounds` | On | Physical contacts by material, clothing and body part. |

### Listener controls

| Short name | Default | Meaning |
|---|---|---|
| `show`, `gaze`, `hands`, `lips` | On | Show life, gaze, hand animation and lip motion here. |
| `breath`, `resting` | 100%, 8 | Visible breathing and resting character budget. |
| `voice`, `breath_sound`, `body_volume` | 80%, 45%, 100% | Voice, breathing and physical sound levels. The breathing master also covers unvoiced tired breaths, the final breath, pressure and recovery inhalation. |
| `breath_idle`, `breath_effort` | 100% each | Resting and post-exertion breathing relative to the breathing volume. |
| `pain_volume`, `fear_volume`, `exertion_volume`, `social_volume`, `passive_volume` | 100% each | Relative levels for injury, emotion, effort, social reactions and displaced air. |
| `voice_mix`, `voiced_tired`, `voice_count` | On, on, 5 | Earlier expressive levels, optional voiced exertion and simultaneous voices. |

`Life.SetActive(on)` starts or stops each part. Simulation and movement work stop when the last served character leaves.
The [settings tests](../../../../../tools/tests/test_hotloader_settings_recovery.py.md) reload both realms, exercise
slider boundaries, compare production adapters and operate both menus.

## Whose is she

`Life.Owns(ent)` (both realms, any value, any time) is true while the layer has a character: then nobody else moves its face, eyes or
body. A ragdoll with a carrier's model counts from the moment it has the model. The answer is kept for the tick. A call to `Life.ForgetOwners()` invalidates the tick cache and advances `Life.ownerRevision` so Active Ragdoll
can refresh its own decisions immediately. The hook `MMDHLLifeOwns(ent, owned)` tells of every change. `Life.Serves(kind)` is the switch and the kind's setting.

## The four stages, for others

`Life.Stage(ent)` on both sides: 1 living, 2 down (struck deadly, still herself), 3 out (only breath and nerves; also somebody unconscious under water), 4 dead;
nil: nobody the layer has. Hook `MMDHLLifeStage(ent, stage, before)` at each change. Whoever takes bodies away: not in stage 2 or 3; `Life.Still(ent)` counts from stage 4.

`Life.Struck(mind, act, kind, part, now, wet)`: what a blow does to somebody who does not feel it any more: its strength times `mmdhl_life_reactions`, the air it presses
out of her, and the sound of that (`mmdhl.lifeVoices.Puff`), under water bubbles. A shot covers what begins with it, so face and body answer at once and the
air is heard after the last hit of a volley, one breath for all of it (`Life.PUFF`); a foot and a fall at once. Hook
`MMDHLLifeBlow(ent, stage, kind, part, s, dir, air, left)` for each, in stages 3 and 4.

The joint controller receives the full 0–2 multiplier. The face and displaced air have normalized limits.
A nonzero hit uses at least the first of the existing 31 network steps. At low settings the air and sound floors
fade with the slider. A volley replaces only its own queued sound. An earlier event that is due survives until
the next simulation tick, a submerged hit cancels a pending dry sound and a second hit cannot restore air spent
by an intervening landing or load.

## Over the net

What lasts is networked on the character (NW2, sent only when it changes): `MMDHLLifeA` and `MMDHLLifeB` (feelings in coarse steps, the
kind of body, whether a tool has her face or eyes, her state), `MMDHLLifeLook` with `MMDHLLifeAt` (whom she looks at), `MMDHLLifeWho`
(her rhythm's seed, temper, voice; 0: lifeless). What happens goes as one message a tick, `MMDHL.Life`: at most 24 events of at most 14
bytes to each player who can see the character. `MMDHL.LifeState` tells clients of the switch. A client may only ask
(`MMDHL.LifeAsk`: one of `Life.ASKS`, an entity, a short text), and the server checks it ([life_server.lua](life_server.lua.md)).

Tests: [test_hotloader_life.py](../../../../../tools/tests/test_hotloader_life.py.md).

Fresh library ragdolls default to lifeless. The host can choose awake or asleep. Existing saves and the lives of NPCs and players keep their own state.

The host sets enemy composure between the ordinary response at 0 percent and the earlier combat mask at 100 percent. It starts at 50 percent. Disposition, aggression and attack decisions do not use this setting.

## State at contact

New senders set bit 30 of `MMDHLLifeA`. The low 30 bits still contain the original moods.
Even a full sample fits a signed 31-bit positive value. The event ID, field widths, hand
data and twelve-bit take choice stay unchanged. On a silent contact, reserved moment
codes 57–63 carry the current state with no audio payload. Earlier readers ignore
these unknown moments and still receive the original contact. Ordinary hit seeds
retain all eight bits.

On an event that also carries a voice, the top three visual seed bits carry the state.
The client supplies their visual variation from the take dice. It does this only when
the sender advertised the format. Older servers retain their entire eight-bit seed.
The field capacity checks must be revisited before growing the mood or moment lists.

If a client has the carrier model and generation but the asset identity has not
arrived, the normal group switches still apply. Active proxies follow NPCs and a
recorded former actor or a client-only corpse follows corpses. An existing character
record is trusted only for its own generation. A recognized carrier with a positive
generation and no other designation follows ragdolls. A model without an initial
announcement retains the early ownership rule until its identity arrives.

Life checks each settings write and reports a failed save to its owner. A changed slider remains effective for the session. On an incomplete write, the previous content is restored when possible. Warnings are limited to one per recipient every five seconds.

The listener selects quiet reactions from no players, other players (the default), their own
character alone or everyone. The four values of `mmdhl_life_player_reactions` run from 0 through
3. This is a client preference.

The first slider edit writes immediately. During a drag, it applies each live value and groups subsequent disk writes within 80 milliseconds. A different control, Lua reload or map shutdown flushes the pending value. Discrete modes, switches and model choices remain immediate.

The first slider change persists immediately. Further changes to that slider within
80 ms share a write. This keeps live updates responsive. Editing another control,
normal shutdown or Lua refresh flushes pending changes. A paused timer can delay
the write until play resumes. An abrupt process exit can lose a pending edit.
Switches and named choices remain immediate.

`Life.MotionTargets` consults player aim only at the movement limit.
The server checks the current viewers. A local body uses this client's aim.
The temporary target table has weak keys and contains no account details.

## Movement defaults

Occasional muscle reflexes (`mmdhl_life_reflex`), brief tension before an ordinary fall
(`mmdhl_life_death_stiff`) and stumbling before a fall (`mmdhl_life_death_motion`)
start enabled. Each can be switched off independently. The shared table drives new
profiles and resets. Saved settings take precedence. See [0611](0611-movement-and-damage.md).

Both realms include [life_landing.lua](life_landing.lua.md) for point-relative contact speeds. Only the server can submit a damage request.

[Water support](life_water.lua.md) runs only on the server. One additional NW2 integer,
`MMDHLLifeAir`, carries a covered-airway flag and four bits of chest restriction.
`Life.Struck` consults the same mechanical gas reserve as pressure and immersion.
