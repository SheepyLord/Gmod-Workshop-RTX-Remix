# hotloader_life_harness.lua

The stage cases check wound-hand continuity as control changes. A limb can settle
without lifting if the pose at the handoff gives it no reason to rise.

The posture scenarios use a generated carrier. The server moves through neutral, sustained
and extreme hip flexion, controller transfer, freeze, a face tool and relief. The client
checks the allowed facial channels and capture mask.

The `killed` fixture first tries to force death through a live NPC’s temporary
body, then models a real NPC death. The `faint` fixture keeps one body held
past its deadline and checks a single wake after release. The `water` fixture
keeps the assistance ray independent from physical support traces.

Runs the Model Hotloader's life layer (`packages/model-hotloader/mmd_hotloader/lua/mmdhl/life*.lua`) under LuaJIT with the game's API
stubbed: a clock, timers, hooks, settings, the net with every message read back as it was written and its bits counted, entities,
ragdolls and players. Started by [test_hotloader_life.py](test_hotloader_life.py.md), one scenario a run:

```powershell
luajit tools\tests\hotloader_life_harness.lua <scenario> <lua\mmdhl folder> [hotloader_life_stub.lua]
```

| Scenario | What it checks |
|---|---|
| `mind` | feelings rise, last and fade; the order of a reaction; starts that wear off; drowsing; nothing repeats; the same seed gives the same evening; the step's length does not matter |
| `hands` | taken up again and again she gets used to it; mirrored poses name only what can move |
| `wire` | the lists fit their bits, every number comes back, nothing flickers |
| `body` | poses come, hold and go; the muscles pull joints the right way and push nobody about; a ragdoll without a wish costs nothing |
| `server` | facts from the game's hooks, one message a tick, few networked changes at rest, budgets |
| `pair` | two who stand together glance at each other: face to face, at a corner, side by side (77 to 103 degrees, a short glance); the first time within some seconds, also when one has stood there for long; nobody looks back at who stands behind her |
| `cast` | one mind through a hit, a stand-in body, death and corpse; awake, asleep, lifeless, frozen, hanging; copies and junk in a dupe; who may ask; switches |
| `last` | a hundred and twenty deaths: stages, the first twitch within two seconds, one chain at a time, pauses that grow, an end; a runner's steps, a shot in the head, each setting, another engine's fall; a jerk is led there and back; what the dead answer to and what not |
| `killed` | a ragdoll of the library: what kills her and what does not, reactions on and off, copies and saves, back to life; whose foot treads on a corpse |
| `drown` | twenty-one times under water: held under for good, out in time, unconscious and brought back, pressed on the chest, carried about, unconscious from the start; what goes over the wire |
| `shore` | how she gets her face out: up within three seconds whatever she weighs in the water, tired in deep water, never where she could kneel; swimming, crawling, landed |
| `water` | the mouth counts, not the eyes; who is told how it goes; the hint, the use key, toggling Life in mid-swim, copies and a new actor on the same entity |
| `faint` | Replays 60 temporary faints twice and steps 80 complete lives. Checks awareness, motion and timing during release, ten pulse sequences, wake-up, interruption, submersion, quick endings, the zero setting and eventual quiet. |
| `stages` | the four stages by the clock with the settings as they are made: how long somebody is down and then without a will, what she does and says meanwhile and what not, how long nothing happens |
| `strikes` | on the server: the stages others are told of, a hit on somebody down takes its share and a second deadly one ends it, face, limb and air for a blow on stage 3 and 4, one breath for a volley after its last shot, the slider, a sleeper who is hit |
| `third` | what the review of the four stages found: the rest of a burst, her own bumps on the floor, how far she is on the wire, somebody unconscious who is shot, a posed face, frozen all over, fire, who stands by, brought back under water, dragged about, clawing over the ground |
| `crash` | something heavy comes down beside her, in the water or on the floor: one start each for the nearest few, a pause, nothing for what is light, slow or far off, nobody who is dying, asleep, dancing, posed or moved by the other engine |
| `toils` | the face of somebody who swims: working and worried, no rest, no pain, gone two seconds after she lies on land; who comes to on her front lifts herself, weak as she is, with her face to whoever is beside her |
| `glance` | a look at the wound now and then in the half minute after a shot, when nothing else holds her eyes |
| `second` | what an independent review found: a mouth on dry land beside the water, the dead who woke, copies and saves of the dead and the lifeless, the switch off and on, a second deadly hit, partial freezes, placed controllers, quiet exposure during pose editing, the frozen picture exception, quiet water, never more than six who move by muscles without a will, a heap at rest |
| `many` | the same limit for the corpses of this game alone |
| `burns` | whoever burns cries out three times and then only now and then, with less in it; a gasp has a second to itself |
| `burden` | Aggregate player and crate weight, sleep, release, support from below, sustained pressure and eventual rest with no scripted shove |
| `breath` | whose breath is heard and when: at rest only with an ear at her face, after an effort fainter each time and gone in ten seconds, never two at once, never the dead; the old switch as a percentage |
| `client` | the natives (a stand-in) are told only what changed; a corpse of this game alone; voices |
| `older` | natives that do not know the newer feelings refuse a whole call that names one: she has the others all the same |
| `page` | the settings page and the right-click menu with made-up panels: every setting has a row, the lists show the character in front, buttons ask, restoring restores, and nested choices carry the accepted NPC token |
| `eeer` | the truce with a stand-in for the Workshop's EEER, and that it is undone |
| `off` | off, or with nobody here, no hook and no timer exists |

The `last` scenario also follows 30 seeded transfers. A hand already at
the wound continues from that contact. A released hand permits different
eligible actions, including rest.

Output: `PASS <scenario>`, or the first check that failed. Exit code 0 or 1. It writes nothing.

Includes a fresh ragdoll with the lifeless default, an explicit wake and the existing awake and asleep scenarios.

The server scenarios also check bringing a lifeless doll to life through the active controller, including a body
first seen under its control. Picking up, carrying over the ground and setting down a passive ragdoll send no
reaction. A shot while held and a subsequent real drop still register.

The check_on scenario exercises Use with a temporary faint, a downed character and both passive stages. It covers a repeated press, held bodies, denied access and Face Poser.

The hurt_face and hurt_breath cases exercise the packed injury, visitor and release moods, the quieter late stages, stroke timing and sound cutoffs. The time limits in the long simulations include the final, widely separated twitches.
The cadence scenario compares early and late pulse strength and frequency across 64 seeds. It checks held and frozen bodies, interrupted schedules and bursts of real damage separately.
The cast scenario keeps game speech and lip motion when there is no replacement adapter.
The [voice suite](voice_recovery.lua.md) covers that adapter with actual generated tables.
The stages scenario checks elapsed time, trunk wounds, growing gaps and distinct adjacent
sounds across 120 seeds. A long conscious phase may contain more than one fear cue and
more than two coughs. The former absolute caps would reject intended recurrences.

The voice_chat_reentry scenario uses the production chat hooks, settings callbacks and
model lifecycle. It checks a player who starts speaking before assignment, restores lip
motion after toggling lips or visibility, and verifies no idle polling after speech ends.

The cut_voice case covers the voice that was active during a sudden change of stage, the last exhale and displaced air under water.

The settings page counts a named drop-down only if it has at least two choices and a selection handler.
The live reaction control accepts 1 percent. The old Boolean fixture still checks that an unversioned
saved 1 means full strength. This separates migration from a new value entered during play.

The live_switch and legacy_switch cases cover changing groups mid-map, sleep when only excluded actors remain, and repeated handovers with both controllers wrapping the same EEER callback.

The trace cases verify host-only recording, an inactive default, scalar-only event records,
bounded memory, explicit saves, pose ownership and on-demand native snapshots.

The snapshot_refresh case checks both directions of a Face Poser handoff on an NPC and a passive ragdoll. The test clock does not advance between capture and Resume.

The enemy composure test retains the full-strength legacy check and compares the ordinary, half and fully guarded reactions in both local and packed mood data. The disposition must not change.

The air reserve for a passive contact still recovers over three seconds. Its late capacity eases
from 80 to 40 percent over seconds 160 to 200, removing the jump at three minutes. Keeping the
fraction spent makes a resting body's reserve independent of the number of observations.

The `resume_hidden` case hides and re-shows one NPC three times without a stand-in.
It checks the actual client-bound fields, a voice choice made while the actor is out
of sight, a different asset on return and a later hit.

The `local_deadline` case checks both group and viewer opt-outs on local bodies with
no server clock. It verifies suspension, elapsed time, new bodies during opt-out, no
late performance or additional death sound and isolation from a model change.

The `player_cues` and `player_mix` cases exercise seven quiet player reactions,
remote delivery and all four local listening choices. They also check that the
same option leaves ordinary NPCs, injury and startle responses alone.

The `clock_matrix` case applies the real carrier release predicate for a local
hide and the no-draw effect. It tests a living entity at three points in its
timeline, viewer and group switches, elapsed time, replacement and fresh actors.
The original clock must expire without a delayed replay or a permanent watcher.
