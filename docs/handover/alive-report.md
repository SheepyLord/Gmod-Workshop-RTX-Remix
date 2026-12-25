# The round "alive": water, glass and characters that feel what happens to them

Claude, 2026-12-24: a lead, eleven agents, each on one part ("lane"), and reviewers who had not written what they
read. On `claude/alive` from `fc5098309`, renderer from the fork's `6317746b2`. Three rounds in one day: the user
played the first build in the afternoon and the third at eleven in the evening, and each time what they said became
the next round.

**Measured** means read in a session of this round or in a program of its own. **Seen** means looked at in a film or a
picture of one. **Offline** means outside the game. The computer was busy nearly all day with other test games and
builds, so times are an upper bound and no proof of speed but where a quiet computer is named; counts, bytes and
physics steps are exact.

## What was asked

The user wanted better water and glass, "including the performance and effects", ragdolls and characters that are
alive and feel what happens to them, their own add-on EEER (Enhanced Entity Animation and Expression Response) built
into the package for the Model Hotloader's characters, and the bullet holes and the ragdoll joints on by default.
Everything had to stay fast.

After the first build: lying ragdolls that "teleport to the get up NPC state", enemies one cannot see, enemies that
forget the player; no breath to be seen and one too loud to hear; nearly nothing after a kill; leftover glass that
nothing hits; foam that "looks too messy"; a wet look that darkens everybody; a switch for every effect; ragdolls that
can drown. After the third they were happy with it and asked for two things more: dead bodies that answer what strikes
them, and four stages on the way from a living character to a passive body. And: "Ship with the new function like
active ragdoll on by default."

## What a player gets

### Characters of the Model Hotloader

**The new defaults** ([ADR 0530](../decisions/0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md)). The
Dynamic Ragdoll Collision Joint is on, with limpness 50, real body weights and anatomical ranges, and shots tear holes
in clothing. A game that saved the joints' old defaults moves once, and what a player set in the ragdoll editor stays,
body by body. Of 157 ragdolls dropped on flat ground, over edges, in piles, from 15 metres and beside a wall, 40
models among them, all came to rest: half within 2.8 s, the last after 5.3. They are looser than before: legs hang
from an edge and cross.

**Who is here** ([ADR 0529](../decisions/0529-who-is-here-and-nothing-runs-without-somebody.md)). One question says
what a character is at the moment, and three hooks say that one came, changed and went. Joints, fingers, holes, sounds
and life run only then. It showed an old fault: a dead player with an imported character was drawn twice until the
next life. That is repaired.

**Faces and bodies made in the natives**
([ADR 0537](../decisions/0537-the-life-of-a-character-is-made-in-the-natives.md),
[ADR 0536](../decisions/0536-a-changed-expression-uploads-what-it-moves.md),
[ADR 0566](../decisions/0566-a-breath-one-can-see-and-a-body-that-is-no-doll.md)). Breath, looks, blinks, feelings,
lips, hands and the start at a blow are motion made for every frame drawn, on faces measured once for each model.

| | Before | Now | How |
|---|---|---|---|
| A blink of one who stands still, uploaded a frame | 2.5 MB (0.8 to 9.6), the whole character | 0.16 MB (0.08 to 1.06) | 19 characters, offline, middle value |
| A standing character with eight bullet holes | 4.90 MB a frame | 3.09 (3.08 without holes) | game, `holes0`, `holes1` |
| A standing character with a life | 3.077 MB | 3.077 | game, `life4`, `life6` |
| A breath at ease lifts the skin of a shoulder | 0.05 units in the first build | 0.38 | offline, one of three characters |

**They are alive** ([ADR 0531](../decisions/0531-life-and-feelings-of-imported-characters.md)). One mind for each
character on the server knows what happened and how the character feels, and each player's natives make the motion.
The same moments, the package before this round with the published EEER against the first build:

| Scene | EEER as published | Now |
|---|---|---|
| a shot in the arm | the character shuts its eyes and smiles | is thrown back, gasps, a hand comes across to the arm, looks at it, then at you |
| somebody waves; the game's camera | nothing | waves back and smiles; tilts its head, a hand to the hair, a smile into the lens |
| fifteen to twenty seconds in which nobody does anything | two blinks and twice a stern look of three seconds | looks at you and away, blinks at its own times, breathes, a small gesture |
| picked up from the front | hangs with its head down | looks at who holds it, draws up its legs, looks up from the ground when set down |
| a gun pointed at it | nothing | wary looks past the gun, a breath and a hand on the heart when it is gone |
| a friend is hurt | goes on smiling at the player | turns round, steps and all, and stays with its eyes |

Over the net a character at ease costs 77 changed numbers and 48 bytes of messages in two minutes. In Lua nothing runs
once a frame. Twelve characters at ease cost the server 9.8 ms of a second, 12.4 in a fight, and with their joints
14.7 more (busy computer).

**From a deadly hit to a still body** ([ADR 0564](../decisions/0564-the-last-moments-and-what-is-left-of-a-body.md)).
In the first build a killed character lay there like a statue from the second second on. Now it sinks with a hand to
the wound, holds on for a while, looks for you, for a friend, for the sky, and lets go with one long breath; nerves
twitch for some time, never two alike, and nothing pushes the body: the hips stay within 0.1 units.

**Four stages from life to death** ([ADR 0576](../decisions/0576-four-stages-from-life-to-death.md)). After the third
build the user asked for more time and named the stages: living, down (some 45 s, still themselves), out (some 35 s,
breath and nerves only), a passive body. One mind decides, everybody else asks. In two films of the last hour an enemy
was down for 54 s and then lay without a will to the end of 95 s, and a friend was down for 39 s and to be seen alive
in every second of it.

**What strikes the dead shows, and is heard** ([ADR 0577](../decisions/0577-what-strikes-the-dead-shows.md),
[ADR 0582](../decisions/0582-faces-that-answer-a-blow-and-finer-holes.md)). In the third build a hit into a dead face
moved the eyes by a twentieth of an iris, and there was no sound. Now jaw, lids, cheeks and eyes lie on soft springs,
the struck limb gives, and the air in the chest is pressed out and heard after the shot. From 60 cm a blow changes
five times as many pixels of the face as before; from two metres it is still a small thing, as the user had asked.

**They can drown, and be saved** ([ADR 0565](../decisions/0565-ragdolls-can-drown.md)). A face under water holds its
breath, gets itself out when nothing holds it, swims, wades and crawls ashore (mouth out after 2 s, on the sand after
13, in one film). Held under it is limp after some 11 s. Taken out and pushed on the chest three times with the use
key it opens its eyes, coughs and looks round. An independent critic called that one of the best scenes of the build.

**Ragdolls use muscles** ([ADR 0532](../decisions/0532-muscles-for-ragdolls-inside-the-dynamic-joints.md)) inside the
dynamic joints: they reach, draw in, hold up their heads, sit, lay a hand on a wound, and sleep. Eleven seconds after
a drop 56 of 70 elbows were more than 25 degrees off their hinge without the joints' new term, 6 of 70 with it.
Somebody you stand on, or a crate lies on, gathers their strength and pushes it off.

**The Dynamic Active Ragdoll** ([ADR 0533](../decisions/0533-active-ragdolls-a-characters-own-muscles.md) to
[ADR 0535](../decisions/0535-active-ragdolls-tell-the-life-layer-what-happens.md),
[ADR 0562](../decisions/0562-what-one-sees-of-a-character-never-jumps.md),
[ADR 0563](../decisions/0563-hostile-means-hostile-and-whoever-is-stood-on-gets-free.md)), on by default since this
evening ([ADR 0578](../decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md)): hit, pushed or lifted, a
character staggers, catches itself, falls and gets up. Its largest fault was an old one: turning to look at whoever
hit it, it was pushed the same way tick after tick by its own neck.

| | Before | Now |
|---|---|---|
| server time a second of a scene (offline, the same dice) | 100 % | 38 % at 120 ticks, 37 % at 66 |
| touched without any force: way walked (offline) | 299 units, at 66 ticks always down | 14 to 38, nobody loses their balance |
| a shot in the arm: the trunk goes backward (game) | 87 to 92 degrees (one film) | 14 to 24, worst 39 |
| elbows on the ground more than 25 degrees to the side (game) | 19 % of 76 s | 0.0 % of 67 s |
| shaking of arms and trunk while getting up (game) | 166 and 86 degrees a second (7 films) | 10 and 11, 8 and 5 (2 films) |
| hit, then round a corner and back: drawn? (game) | 4 of 6 not, alive and an enemy | 5 of 5 at once; the sixth had died |
| everybody alive drawn and over a floor, after spawns on slopes (game) | not asked | 4,021 looks, none missing |
| hostile, hit every 6 s: attacks or closes in (game) | 32 % of the time | 88 %, and 57 % in a later run in which every blow counted |
| the user stands on it (game) | stands up under them after 13.7 s, in one tick | throws them off after 3 to 6.6 s (six times) |
| shot dead: nobody drawn (game) | not measured | 0 of 879 pictures at six deaths |
| beside a wall, on their front: on their feet after (game) | 16 to 35 s | 6 to 7 s, four of four at the first try |
| the gun of one shot dead, turned from one picture to the next (game) | across | 10, 17, 22 and 44 degrees |

### Sounds

A part of their own ([ADR 0538](../decisions/0538-the-packages-sounds-are-a-part-of-their-own.md)): 6,067 clips,
106.6 MB in five archives, for characters, water and glass. One hears which part of a body strikes, on seventeen
grounds, clothed or bare ([ADR 0539](../decisions/0539-imported-characters-are-heard.md)); forty voices, each with its
own gasps, laughs, coughs and cries. The first blow of the first fall on a new ground takes 0.26 ms instead of 4.4. In
the first build a breath was 7 dB louder than a footstep, and in first person one heard one's own without end; now it
is heard with the ear at somebody's face, one person at a time
([ADR 0569](../decisions/0569-breath-is-heard-close-by-only.md)). Beside an add-on that answers every sound the
package's are heard once and the game's thuds not at all
([ADR 0574](../decisions/0574-a-sound-muffler-is-asked-last.md)). **No person but the user has listened to the
clips.** They were measured, which finds clicks, noise and wrong lengths, not what is ugly.

### Water

- **Every hand, foot and falling body meets the water by itself**
  ([ADR 0541](../decisions/0541-what-a-body-does-in-the-water-is-found-part-by-part.md)): small white torn pieces,
  clear strands and beads, strings that run off fingertips and hair, single silver bubbles from a mouth, sounds by
  size and speed.
- **Foam is calm** ([ADR 0570](../decisions/0570-white-water-is-a-film-and-a-cloud.md)): a white burst that breaks
  into cells and strings and is gone after about two seconds, a third of the area of the first build, nothing for
  walkers, drops and rain.
- **Wet is where water was** ([ADR 0573](../decisions/0573-wet-is-light-and-lies-where-the-water-was.md),
  [ADR 0571](../decisions/0571-smoke-and-spray-are-sprites.md)): a wader's legs, the side a splash came from, the
  shoulders in rain. Colours keep their brightness; one sees it by sheen and by drops of 2 to 6 mm.
- **Sunlight dances under water** ([ADR 0554](../decisions/0554-sunlight-under-water-follows-the-waves.md)), what lies
  there stays sharp while one walks ([ADR 0555](../decisions/0555-what-is-seen-through-water-keeps-its-place.md)):
  detail of 4 to 8 pixels keeps 98 % of what it has at rest instead of 70. A dive is no longer one flat colour
  ([ADR 0556](../decisions/0556-the-waters-own-light-replaces-the-engines-fog.md)), and where a lake has no bed one
  sees deep water instead of a hole
  ([ADR 0580](../decisions/0580-a-look-under-water-that-meets-nothing-sees-water.md)).
- **RTX Water starts with its own defaults**
  ([ADR 0540](../decisions/0540-rtx-water-starts-with-its-own-defaults.md)); things ride the waves, and a character
  can stand and dance on the water ([ADR 0542](../decisions/0542-riding-the-waves-standing-on-the-water.md)).
- **The native core** ([ADR 0543](../decisions/0543-rtx-waters-core-the-same-waves-for-less.md)) makes the same waves
  in a third of the time and hands them over in 0.06 to 0.11 ms a frame of the game's thread instead of 0.7 to 1.0. At
  gm_construct's lake a frame takes 7.2 to 6.9 ms while waves run, 6.2 to 7.5 over calm water (1920x1080, Ultra, one
  launch, `last`).

### Glass

- **It breaks like glass** ([ADR 0550](../decisions/0550-broken-glass-has-a-look-of-its-own.md)): daggers with chipped
  edges, cracks that show the face they lean on, a hole of the shape that went through. Windows are tempered, wired or
  ordinary by where they stand ([ADR 0551](../decisions/0551-windows-are-the-glass-their-place-asks-for.md)); whoever
  breaks one goes on through it, bullets too, and a blast breaks the windows near it
  ([ADR 0552](../decisions/0552-what-breaks-glass-goes-on.md)).
- **What is left in a frame comes off** ([ADR 0567](../decisions/0567-what-is-left-in-a-frame-is-loose-glass.md)):
  seven pistol shots for ten shards, twelve blows of a crowbar for eight, a walk through it for what the body met; the
  same for everybody on a server.
- **Loose glass gives way** ([ADR 0568](../decisions/0568-loose-glass-gives-way.md)): some 9,300 dice lie after a pane
  of 120 x 132 units, and feet, a dragged crate, bullets and a grenade move them; it lies on tables, crates, lifts and
  stairs, too ([ADR 0579](../decisions/0579-loose-glass-lies-on-what-stands-there.md)). Tempered glass comes down as a
  curtain. All of it is worked out beside the game's own thread.

### The renderer

- **Smoke, dust, spray, mist and breath are lit**
  ([ADR 0544](../decisions/0544-see-through-particles-are-lit-from-a-grid-of-their-own.md)); under the default sky
  every see-through sprite of the game was black. Explosions, muzzles and bullet hits throw clouds into the air now,
  not stains onto the wall behind them, and dust has the colour of earth; by torchlight bullets into sand leave no
  dark squares any more. Somebody in the player's own flashlight keeps their colours
  ([ADR 0581](../decisions/0581-the-flashlight-does-not-outshine-the-eye.md)).
- **Broken glass shines, light goes through it, and lamps stand in windows and water**
  ([ADR 0545](../decisions/0545-closed-bodies-of-glass.md) to
  [ADR 0547](../decisions/0547-lamps-in-the-mirror-of-glass-and-water.md)). By a rim 95.8 % of the rays ended black,
  now 0.7 (a test without the game).
- **Flying water has motion, and a lake behind something clear keeps its sky**
  ([ADR 0549](../decisions/0549-moving-water-has-motion-and-water-behind-something-clear-its-sky.md)).
- **No second, pale weapon after a first start** (runtime patch 0204). While the shaders compiled, the renderer could
  keep a view model of that time, which followed the camera until the map was left. A cold start with one compiler
  thread shows it in every picture with the renderer before, and in none of five with this one.
- **A scene without any of it runs nearly the shaders of before** on NVIDIA cards
  ([ADR 0559](../decisions/0559-new-parts-of-the-renderer-cost-nothing-where-nobody-uses-them.md)).

### Switches and the guide

**New effects**, a page at the top of the RTX Remix tab
([ADR 0572](../decisions/0572-every-effect-has-a-switch-a-player-finds.md)): a large switch for each effect, the
dearest first, a button to the page with the rest, and one button that puts everything back. Off is off at once: with
everything off in a scene with bodies flying about no drop was in the air (1,109 before), nothing wet, no hook or
timer of the round left. Every page can be used in the narrow column the menu gives it, also beside an add-on that
enlarges its letters. The guide has a page **Things to try**. All in seven languages; the translations are ours and
not yet read by a native speaker.

### EEER on the Workshop

The user's add-on itself, for the game's own models, has an update of its own ready (41 commits in its repository, not
in this one; not uploaded). Bodies come to rest 20 to 40 seconds after death, a face that somebody has posed comes
back whole after a wound, and it leaves the package's characters alone. With eight people standing it writes 66 face
values a second instead of 8,110 (counted in the game).

## What it costs

The third build against the published package on a **quiet computer**, 3840x2160 with the user's settings, two
launches of each in turn (mean of a frame in ms; the first launch of the new one still compiled shaders in three
scenes, which are left out):

| Scene | Published | Now |
|---|---|---|
| gm_construct, nobody there | 11.02, 11.10 | 10.83 |
| two characters | 10.63, 10.95 | 11.10, 11.84 |
| looking down on the lake | 12.41, 12.55 | 12.61 |
| at the shore | 12.46, 12.58 | 12.39, 12.22 |
| three crates into the water | 13.31, 13.11 | 15.40, 14.51 |
| a pane breaks | 12.59, 12.59 | 12.39 |
| its heap at rest | 12.65, 12.60 | 12.73, 11.82 |

So a map, the lake and glass cost what they did, characters some 6 % more, a large splash 9 to 13 % more while it
lasts. The user: "I don't see a framerate drop compared to the last build."

## What the reviews found

Every part was read by an agent that had not written it, with programs of its own and without starting a game. In the
first round 158 findings, 13 of which would have broken something for a player; two of the renderer's parts joined,
six more; in the second round 92, nine of which would have broken something; in the third 27, and four. After the
second a critic who knew nothing of the work played the builds like a player.

| Part | Looks | Breaks | Hurts | Small | The worst |
|---|---|---|---|---|---|
| Defaults | 2 | 0 | 1 | 2 | real body weights would have replaced what a player set in the ragdoll editor |
| Natives | 2 | 3 | 5 | 8 | walking up to a character that got its life beyond 3,500 units ended the game; a crafted model of 54 KB held the loading thread for hours |
| Life | 3 | 3 | 6 | 9 | a player could come back to life with the dead mind of their corpse |
| Sounds | 4 | 0 | 5 | 14 | a file read in the background could damage the next map's Lua |
| Active ragdolls | 2 | 1 | 7 | 9 | a character tied until it was exhausted was never handed back: it floated off and kicked for good |
| Water | 4 | 2 | 11 | 19 | a third of what was thrown into the water went in without a wave or a sound |
| Water's native core | 1 | 1 | 2 | 6 | whoever walked past a raised pool threw water out of the dry floor |
| Glass | 2 | 3 | 8 | 6 | half of the straight runs through a window ended stuck in it |
| Renderer: particles, glass, wet things | 2 | 0 | 4 | 11 | every large shader had grown for every player, also where nothing of it is to be seen |
| Renderer: water | 3 | 0 | 4 | 8 | every pool under a roof had a glowing rim by day |
| **Second round:** life | 2 | 2 | 11 | 10 | somebody shot dead under water came back to life when taken out |
| active ragdolls | 1 | 2 | 5 | 7 | spawns on stairs and hills ended under the terrain |
| natives | 1 | 1 | 2 | 5 | in the first picture of every life the chest was flung away, the farther from the map's origin the more |
| glass and switches | 1 | 1 | 4 | 9 | half of the water's switches did nothing in the build the user had |
| loose glass | 1 | 2 | 6 | 7 | with RTX Water on the map chance decided whether a tempered pane was drawn |
| water, core and wetness | 2 | 1 | 4 | 13 | every water was taken to lie at height 0: bubbles rose out of gm_construct's lake through the air |
| **Third round:** the four stages | 1 | 1 | 6 | 4 | the rest of a burst from an automatic weapon took nearly all of the second stage |
| active ragdolls on by default | 1 | 0 | 3 | 7 | a character that a player may not hurt fell over at the hit all the same |
| sharing with guests | 1 | 3 | 1 | 2 | a host with some 800 saved characters would have let nobody in |

What a player would have met is repaired, nearly all of it with a test that fails on the code before; limits that were
left are named below. EEER's own update was reviewed the same way: seven findings, all repaired. The findings of the
third round are repaired as well, but one: a material archive that is damaged on a guest's disk without a change of
size is not noticed.

## What grew

- **The renderer's file: 542.6 to 713.4 MB.** Each new part is there twice for the large shaders, with and without.
- **The package: 3.46 to 3.78 GB** (3,774,660,250 bytes for the third build, 3,779,554,875 for the last candidate of
  the night). **Garry's Mod refuses a `.gma` with more than 4 GiB of data (4.29 GB).** The next round has little room;
  the first place to look is the renderer's file.
- **The first start with a new renderer compiles more shaders**: 34 ms a frame for the first 25 s in the map, one stop
  of 0.8 s, then 12 ms (3840x2160, a renderer the driver had never seen, quiet computer).

## Tried and dropped

- **Clear sheets of water**, three versions: a film over a lake looks like a pane of dark glass, because the renderer
  splits a reflection off at the first clear surface only. **A film of water over the player's view** cut away what
  they hold.
- **Darkening wet things** as soaked cloth does: true, and it makes painted characters grey. It is a slider now, at 0.
- **Foam as a hard white lace**, and foam as soft islands: threads all over the water, then a plastic bag.
- **The renderer's own GPU particles**: spawned, moved and drawn by its log, seen by nobody. The cause is not known.
- **Words** for the characters: 176 phrases were cut and are in no archive. **Voiced panting**: 55 clips, spoken
  rather than felt.
- **Broken glass as one rigid body a die**, or as pictures on hills that deform. **Laminated glass** is not begun.
- **Water that bends round boats and slows down in the shallows**: both change the waves the user likes.

## What is not proven

- **More than one player**: a handful of short games of the last hours, host and guest on this one computer. The same
  characters, glass, water, deaths and a rescue were seen on both screens, without a Lua error; in two and a half
  minutes life sent 1.4 kB and glass 1.3. They found faults that no harness had
  ([ADR 0584](../decisions/0584-a-guest-fetches-the-characters-that-stand-there.md)). No second computer, no dedicated
  server and no second guest was in it. Read in the code and not played: where a server has the package but did not
  start with RTX, its guests with RTX get no characters, glass and sounds of the package. Guests without the package
  see ERROR signs where a character stands, and plates of the game's own glass where a pane stops them.
- **One computer**: RTX 5090, the public build's engine, Windows 11. Not run with this round's code: AMD and Intel
  cards, cards with 8 GB, a headset, a dedicated server, the x86-64 and dev branches.
- **Speed in detail.** The table above is one map and seven scenes. What loose glass, foam, wet things and thick smoke
  each cost the card was never measured by itself; the order of the switches on New effects rests on numbers from a
  busy computer, smoke's place on a guess.
- **Explosions by torchlight** and a smokestack with the last renderer: not filmed. By day they are right.
- **The user's invisible enemies**: four causes were found and repaired and a watch stands behind them, but which of
  them the user had met is not known.
- **Frame generation** over flying and sunlit water: every moving vertex says where it was, no film shows it.
- **Copies and saves of the dead, a killed ragdoll that gets up from its menu, a basin**: in the harness, not in a
  game.
- **Of the last hours' work, by test only**: of what the review of the four stages repaired the friend who looks, fire
  and frozen bodies; the sound of a body that is dropped; the gasp of somebody beside whom a crate comes down; getting
  up beside a wall from one's back (in 7 of 24 it took longer than 10 s, in five of them longer than 40, where the
  wall had been set down through their limbs); corpses in a game without the active ragdoll and without kept bodies.
- **Loose glass on a lift or a door of the map's own brushes**: with stand-ins only.
- **A fight on a slower computer.** Active ragdolls are on for everybody now: six bodies at once at most, and one more
  only while the feature's tick has room for it. How that feels on a processor half as fast nobody has seen.
- **The game's quick save and load in the middle of a fight**: repaired after a review, tried in the harness only.
- **Other add-ons that change ragdolls at a death** hear of our bodies as of the game's own; two add-ons that push the
  same body at once were not tried, nor active ragdolls in the hands of VR.
- **Whether issues 39 and 40 on GitHub are the second, pale weapon** that is repaired now is not known.

## Known, and left as it is

- Other players' flashlights and lamps of other add-ons burn whoever stands near them to white; the player's own no
  longer does ([ADR 0581](../decisions/0581-the-flashlight-does-not-outshine-the-eye.md)). A near floor of light tiles
  under a dark sky is still almost white in it.
- In water with a low refractive index a wave far away can show a black hill for a moment after a big fall
  ([ADR 0580](../decisions/0580-a-look-under-water-that-meets-nothing-sees-water.md)). A cure is written and waits:
  the bench lost the graphics device once while it was tried, for a reason that is not known.
- In the noon sun one hardly sees how deep somebody stood in the lake: colours may not get darker, and nothing glints
  on pale skin in the open shade.
- **A fight of twenty characters is heavy.** At 120 ticks a second a picture of it took 741 ms in the evening's build.
  Active ragdolls take only the time the server has now
  ([ADR 0578](../decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md)): 68, 48 and 43 ms in its first
  fifteen seconds, 30 with them off, 22 while the twenty only stand there (another run, a quieter computer).
- The head steps by 1.5 to 1.9 units when the physics take a body. A repair is begun and not in: for somebody who runs
  it would have drawn them twisted for a moment.
- Soaked hair is as light as dry hair.
- Loose glass does not lie on somebody's body, and on a very detailed model it can stand a little over what one sees.
- Ground that a map lays as decals over an older one, as the user's remaster of gm_construct does, stays dry at the
  shore.
- **Meant so:** long hair sinks into the floor under somebody who lies, because the collision of MMD hair with the
  world is off by default.

## What is left

- **The recordings and the public repository**: the user has to say whether they may lie there. Until then the package
  workflow on GitHub cannot build the part.
- **EEER's upload**, and what guests of a server get (above): the user's word.
- **Hair of somebody who lies does not sleep**: some 100 MB a second go to the card for it. The largest saving left.
- **The player's coat**: automatic PBR replaces a player model's texture and the player's colour is lost with it.
  Older than this round.
- **EEER on a server**: only the host has its menu and death camera, because its client file is larger than the 64 KB
  the game sends. A first step lies on its branch `alive/eeer-players`.
- **Lamps shine straight through water.** The maps' own glass does not bend light, and frosted glass is a picture.
- **Two shaders of the sky** (`numos_horizon_air`, `numos_sun_rays`) are not prepared at the start, so the first
  traced frames of a game wait for them.
- **Light in the mouth and toes**, left out of this round.

## Where the evidence lies

`out/alive` of the main checkout: the lanes' reports and reviews (`reports`), pictures (`film`), a page to listen to
the sounds (`listen`), the state page `RUNNING.md`. The sessions with their films, probes and numbers: `out/lab` of
the round's worktree `out/worktrees/alive`.
