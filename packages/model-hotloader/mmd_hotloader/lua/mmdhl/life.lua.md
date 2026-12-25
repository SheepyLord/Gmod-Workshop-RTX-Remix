# life.lua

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
| [life_burden.lua](life_burden.lua.md) | What bears on a ragdoll: somebody who stands on her, a crate | server |
| [life_server.lua](life_server.lua.md) | The facts (hits, noises, hands, water, people), the minds, what is told to clients | server |
| [life_client.lua](life_client.lua.md) | Feelings, looks and events to the natives, which draw them | client |
| [life_voice.lua](life_voice.lua.md) | Whose voice says what, lips, breaths one hears | client |
| [life_eeer.lua](life_eeer.lua.md) | Peace with the Workshop's EEER | server |
| [life_ui.lua](life_ui.lua.md) | The settings tab and the right-click menu | client |

Facts, not faces, go over the net: the server says "hit, in the left arm, from there, this hard" and "her pain is 0.6", and each
client's natives (`source/mmdhl/native/life.cpp`) make breath, blinks, looks, faces, hands and lips of it. No Lua of the layer runs
once a frame.

## Settings

`Life.SETTINGS` are the server's (replicated; its host changes them), `Life.CLIENT_SETTINGS` each player's own. None is archived; what
somebody changes is kept in `data/mmd_hotloader/life_server.json` and `life_client.json` until it is back at its default, as
[damage.lua](damage.lua.md) does. `Life.Number(name)` reads one by its name without `mmdhl_life_` (`''`: the switch).

- Server: `mmdhl_life` (1), who lives: `_npcs` `_ragdolls` `_players` `_corpses` (1 each); `_ragdoll_state` (0 awake, 1 asleep, 2
  lifeless: how a spawned ragdoll begins); `_feeling` `_lasting` `_lively` (percent); `_muscles` (1: ragdolls use them where the
  dynamic joints are on); `_guns` (1: afraid of a weapon pointed at them); `_dying` (7: about how many seconds she holds on after a deadly hit), `_twitch` (100 %), `_reactions` (1: the dead
  react), `_run_on` (1: a runner's steps), `_headshot` (1: at once), `_mortal` (100: the damage that kills a ragdoll of the library, 0 never); `_drown` (1), `_drown_hold` (15 s of air), `_drown_back` (30 s in
  which she can be brought back, 0: she only faints); `_float` and
  `_weight` (percent of the game's lift and of a body of that size); `_body_sounds` (1, read by the sounds of bodies).
- Client: `_show` `_gaze` `_hands` `_lips` (1 each), `_breath` (100 %: how much one sees of it, 0 to 200), `_voice` (80 %), `_breath_sound` (45 %), `_body_volume` (100 %),
  `_resting` (8: how many who lie still breathe at a time, the nearest first).

While the switch is off, or nobody is here, no hook, timer or message of the layer exists: `Life.SetActive(on)` calls each part's `on`
and `off` (`Life.parts`), and the server's half starts its timer when the first character appears.

## Whose is she

`Life.Owns(ent)` (both realms, any value, any time) is true while the layer has a character: then nobody else moves its face, eyes or
body. A ragdoll with a carrier's model counts from the moment it has the model. The answer is kept for the tick. The hook
`MMDHLLifeOwns(ent, owned)` tells of every change. `Life.Serves(kind)` is the switch and the kind's setting.

## The four stages, for others

`Life.Stage(ent)` on both sides: 1 living, 2 down (struck deadly, still herself), 3 out (only breath and nerves; also somebody unconscious under water), 4 dead;
nil: nobody the layer has. Hook `MMDHLLifeStage(ent, stage, before)` at each change. Whoever takes bodies away: not in stage 2 or 3; `Life.Still(ent)` counts from stage 4.

`Life.Struck(mind, act, kind, part, now, wet)`: what a blow does to somebody who does not feel it any more: its strength times `mmdhl_life_reactions`, the air it presses
out of her, and the sound of that (`mmdhl.lifeVoices.Puff`), under water bubbles. A shot covers what begins with it, so face and body answer at once and the
air is heard after the last hit of a volley, one breath for all of it (`Life.PUFF`); a foot and a fall at once. Hook
`MMDHLLifeBlow(ent, stage, kind, part, s, dir, air, left)` for each, in stages 3 and 4.

## Over the net

What lasts is networked on the character (NW2, sent only when it changes): `MMDHLLifeA` and `MMDHLLifeB` (feelings in coarse steps, the
kind of body, whether a tool has her face or eyes, her state), `MMDHLLifeLook` with `MMDHLLifeAt` (whom she looks at), `MMDHLLifeWho`
(her rhythm's seed, temper, voice; 0: lifeless). What happens goes as one message a tick, `MMDHL.Life`: at most 24 events of at most 14
bytes to each player who can see the character. `MMDHL.LifeState` tells clients of the switch. A client may only ask
(`MMDHL.LifeAsk`: one of `Life.ASKS`, an entity, a short text), and the server checks it ([life_server.lua](life_server.lua.md)).

Tests: [test_hotloader_life.py](../../../../../tools/tests/test_hotloader_life.py.md).

Fresh library ragdolls default to lifeless. The host can choose awake or asleep. Existing saves and the lives of NPCs and players keep their own state.
