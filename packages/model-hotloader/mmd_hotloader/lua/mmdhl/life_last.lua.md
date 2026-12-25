# life_last.lua

The last moments of an imported character and what is left of her afterwards ([life and feelings](life.lua.md), ADR 0564). Arithmetic only,
both realms: the server plays it for the bodies it has, a client for a corpse only it has.

Four stages (ADR 0576; `L.Stage(mind)`, for others `Life.Stage(ent)`): 1 living; 2 *down*: a deadly hit has struck her and she has not died, she is still herself
(`mind.state` `dying`: `falls` and `holds` below); 3 *out*: nothing of her own will any more, only breath and nerves (`going`: `lets`; somebody unconscious under water
is there too); 4 dead (`dead`: `nerves`, `still`).

`L.Begin(mind, now, sudden, seconds, known)` (called by `K.Die`) makes a plan from what is known of the death and from her dice. Its parts:

| Stage | How long | What |
|---|---|---|
| `falls` | up to 3 s | who ran faster than 95 units a second makes two to four steps more, each weaker; who stood keeps some tone and sinks; a hand to the wound, the other for the ground, the head last. Another engine's fall (`driven`) is waited for (`L.Down`) |
| `holds` | 30 to 70 s of the setting's 45, drawn; a hard blow and a gentle nature shorten it | two timelines: her body out of one bag (`L.BAG`: a hand presses the wound, a heel draws up and pushes, tries to raise a shoulder, on her front an arm that reaches out and some strokes of a crawl, the knees drawn up, the hand before her eyes and back to the wound, a hand for whoever is with her, fingers close on nothing, the head to the other side, a rest), about one movement a second for twelve seconds, then with more and more time between (`L.Pace`), slower and weaker; her eyes out of another (`L.EYES`: whoever did it or is with her, a friend, the wound, the sky). A few quiet words (`L.Says`), never a cry but for a new hit. Never the same twice running; with the arm and the leg that lie on top (`L.Upper`). One of five does less |
| `lets` | 20 to 55 s of the setting’s 35 | By now the fingers have loosened and the eyes no longer track. The head drifts in the direction it already leans. Short groups of twitches alternate with quiet breaths, then one final breath. |
| `nerves` | about 34–55 s at the default, shorter for an immediate loss of consciousness from a head shot | Ten to seventeen groups at the default, starting within two seconds. Early groups can repeat a smaller pulse twice. The gaps grow until one last hand or foot motion. A short stretch of one leg can fit between groups. The slider changes the duration, number and strength. Zero disables them. |
| `still` | for ever | nothing. `Life.Still(ent)` counts |

A normal transition from down to unconscious starts about three seconds before the end of `holds`. `L.Pose` samples
the joints and releases an unfinished reach where it is. A wrist, elbow or heel gives way, a blink interrupts the look,
and the two hands relax in sequence. Awareness follows a smooth curve through the boundary and reaches zero within
another 1.45 s. A shorter stage shortens this movement. An immediate loss of consciousness skips it entirely.

`L.Faint` and `L.FaintStep` use the same gestures for a temporary faint within its existing wake-up time.
`L.Nerve` varies the timing, body part and order across ten sequences, for example a calf and then a foot or a wrist and
then the fingers. The uppermost free side is preferred. The next pulse in a group is weaker. After the final breath
the time of each group comes from the character's own schedule. An expired sequence stays quiet when the game resumes.

A shot in the head (`known.head`) takes her will in the same moment, whoever has the fall: she is in the third stage at once, for 10 to 25 s of the setting's 35; no word,
most times arms that come up stiff for two to five seconds with a fine tremble (7.5 a second, 1.7 degrees), both bent or one straight and one bent, then
breath, a few twitches and one long breath out. (With that setting at 0 she is dead at once. A shot in the head upon somebody who is down already ends it: `L.End`.)
What one sees from some metres away (`L.BIG`) comes every six seconds at least while she is still herself.

- `L.Step(mind, now)` steps the dying (the mind calls it), `L.Nerves(mind, now)` the dead: it returns when to ask again, nil when she is still.
  Acts go through the mind's queue (`K.Do`) like all others.
- `L.Pose(body, now, act, base)` plays the poses of this file through the muscles of [life_body.lua](life_body.lua.md); `base()` gives her
  joints' angles as she lies. Every muscle moment has its counterpart on the next body: nothing here pushes, lifts or turns a body as a whole.
  A hand that is pressed to the front of the body comes up first and then over: straight across, the forearm is caught at her side.
  All of them are *led* (life_body.lua): a wish that stands a few degrees away pulls too weakly to move a limb that lies on the ground.
- `L.End(mind, now)` ends it now (a second deadly hit: the head, a grenade), `L.Hurry(mind, now, share)` lets any other hit take its share of what is
  left, of both stages alike; not the hit that struck her down, and of the same burst (`L.BURST`, 1.2 s) a tenth. `L.Fells`: a bullet of that burst that would end it takes her will only.
- What a blow does to a body that does not feel it (`jerk`): `L.JERKS`, by body part; a volley counts from where she lay before its first bullet.
- `L.Rank(list, n)`: who of the dying and the dead may move by muscles: the nearest `L.BODIES` (6) of all, of the dead the nearest `L.DEADS` (4). Asked ten
  times a second on the server and on a client for its own corpses; for the others nobody pulls at a joint. Whoever has a place keeps it until somebody is a
  quarter nearer. `L.Takes(list, who, dead)`: somebody begins, at once where there is room. `L.Place(who, dt)`: how much of her muscles her place lets
  through, coming and going within `L.FADES` seconds: a pull that is switched in the middle of a movement is a jerk nobody meant.
- `L.Reflex(mind, now)`: how much a blow still jerks a limb of somebody who does not feel it: whole for half a minute after the last breath,
  gone after a minute and a half; an unconscious one has most of it.

Only `hit`, `land` and `press` are impacts in `K.TOUCHES`. Picking up, carrying and releasing a body are silent. An actual landing still counts. A blow jerks the limb it met (`jerk`), weight on the chest
makes the head roll and the arms open (`pressed`), a current draws the whole body together while it lasts (`shocked`). Faces of the dead are
the natives' (`source/LIFE.md`).
