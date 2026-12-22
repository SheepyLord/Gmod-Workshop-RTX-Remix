# GitHub issue 41, phase 4: bullet holes for players who see a character later, corpses, duplicates and saves (2026-12-21)

Phase 4 of [issue41-hotloader-damage-plan.md](issue41-hotloader-damage-plan.md), started on the user's "Yes, start
phase 4" of 2026-12-21 after [phase 3](issue41-phase3-report.md). Built by Claude on the branch `issue41-plan`,
merged on 2026-12-22 ([below](#the-merge)). [ADR 0450](../decisions/0450-bullet-holes-for-later-players-corpses-and-copies.md). The feature
stays off by default (`mmdhl_damage` 0) and is not announced: no changelog line, no README or Workshop text. The phase
itself was Lua only (`packages/model-hotloader/mmd_hotloader/lua/mmdhl/damage.lua`); the user's fix after it, [a hit in the
pose it was made in](#a-hit-in-the-pose-it-was-made-in), and [a code review](#the-code-review-and-what-it-changed) of all
phases changed the Model Hotloader's natives too, and so did [the review before the
merge](#the-review-before-the-merge), which replaces some of what is said here. No runtime or loader change.

**Numbers.** Phase 3's decision record was committed as ADR 0445; `main` has since given 0445 to the old API clients'
material fix and other branches hold 0446, 0447 and 0449, so it is now
[ADR 0448](../decisions/0448-bullet-holes-from-the-games-hits.md), and this phase's is 0450. Phase 1's runtime patch was 0146
on the branch and is 0152 since the merge, after 0147 to 0151.

## What was built

- **The server's hit log**: each entity's last 64 hits, kept in a table of its own (not a field of the entity, which the
  duplicator copies into copies by reference) and dropped when the entity carries another character.
- **A game asks for a character's log when it gets a new instance for it**: a player who joined, a character that comes
  back into sight (the Hotloader releases a dormant entity's instance, so its holes went with it), a pasted copy, a
  loaded save, a corpse the server keeps. The server answers only with a log that holds hits, at most 20 a second and
  64 at once per player; a game asks at most 8 every half second.
- **Serials**: each hit carries the server's serial beside its seed (2 bytes more a message); each instance remembers its
  newest 128, so a log paints only the hits it lacks, and a hit that comes live while its log entry waits is painted
  once.
- **Replays a few hits a frame**: oldest first, at most 2 ms a frame, the newest up to the player's holes per character.
- **Corpses**: a corpse the server keeps and a player's ragdoll take the log with its serials; a player's next life
  starts without holes. On a game that saw the death, a hit for an NPC or a player that gave its instance to its corpse
  (often the shot that killed it) lands on the corpse; the holes' record already followed the instance there.
- **Duplicates and saves**: the entity modifier `MMDHLDamage`, stored when the entity is copied (`PreEntityCopy` chained,
  as the Hotloader's carrier does for its own state), with the hits as plain numbers; a paste or a loaded save checks
  every value, keeps the last 64 and gives the hits new serials with their old seeds.
- **Show holes on this computer**: off clears every character on that computer, as its tooltip says; on again asks for
  every log again. Phase 3 had only stopped painting new holes.

## Tests

- **Lua under LuaJIT** ([hotloader_damage_harness.lua](../../tools/tests/hotloader_damage_harness.lua.md)): two new
  scenarios, `log` (the server: the log's order and size, the message's seed and serial, the answer to the player who
  asks and to no one else, nothing without hits or with the switch off, the requests' rate, a log that goes with its
  character, corpses and players' ragdolls, a player's next life, a copy's numbers, a paste's new serials and seeds,
  the checks on a dupe's data, the clear) and `replay` (the client: one request per new instance, again back in sight,
  none for a client-only entity, the hits an instance lacks painted oldest first two a frame at the stubbed clock, a
  live hit not painted twice, both messages read, a long log cut to the holes per character, a clear dropping queued
  hits, a hit on an NPC landing on its corpse, the holes following the instance, Show holes off and on). Five
  mutations of `damage.lua` (no dedup in `D.Apply`, no corpse redirect, no clear at respawn, the seed kept as the
  serial, no clear when holes go off) each fail a scenario.
- **Python**: [`test_hotloader_damage.py`](../../tools/tests/test_hotloader_damage.py.md), 13 tests, runs the five
  scenarios.
- **In the PoC** (a test package from the branch, the public build, gm_construct, `mat_queue_mode 2`, the character the
  add-on comes with; a server helper that fires real bullets, spawns citizens carrying the character, kills them with a
  real bullet, keeps an entity from the player's game, copies with the duplicator and saves and loads with `gmsave`):
  - **A copy**: six holes on a ragdoll, copied and pasted beside it with the duplicator; the copy's game asked for its
    log, painted six hits, and showed the six holes.
  - **Out of sight and back** (`SetPreventTransmit`): the ragdoll went dormant on the client and its instance was
    released; four bullets hit it meanwhile and its game painted none; shown again, it had a new instance, asked for
    its log and painted all ten hits.
  - **An NPC and its corpse** (`ai_serverragdolls` 0): five holes on a citizen; killed by a real bullet, its client-side
    corpse had six, the five and the one that killed it.
  - **A save**: `gmsave.SaveMap` held two damage modifiers (10,395 bytes in all); after `gmsave.LoadMap` both ragdolls
    came back, asked for their logs and painted ten and six hits.
  - **Show holes on this computer**: off left both characters whole with no masks; on again, both asked for their logs
    and had their ten and six holes back.
  - **Frame time while a log is painted** (16 hits, holes turned on again): median 7.84 ms, mean 7.99 ms, the slowest
    frame 15.9 ms; before, steadily, 7.80 ms, 7.89 ms and 13.4 ms.
  - **Counters**: every reading had as many masked draws as bound ones but one, taken during a frame (49,945 against
    49,942), equal again at the next; none without a draw, none stale.
  - **A second run for the corpses** (a client-side corpse seen from above: a hole in her dress; the NPC killed into a
    corpse the server keeps, `SetShouldServerRagdoll(true)`): the server's corpse took the NPC's log, three hits and the
    one that killed it; this game had passed the NPC's instance to the corpse, so its log's four serials were all there
    already and nothing was painted twice; two more bullets on the corpse made six holes (corpses take holes).
  - **A save with that corpse**: the save held its log; after the load the Hotloader had brought the corpse back with its
    character, its game asked for the log and painted the six hits, of which three made holes (see the limits).
  - Kept from this game with `SetPreventTransmit`, the corpse the game had made did not go dormant within 2 s (the
    ragdoll spawned in the first run did), so that step tested nothing.

## What was not tested, and limits

- **Hair and skirts that physics moves, on a dedicated server**, and for a hit no game painted as it happened, are posed
  by the nearer of two shapes (see [below](#a-hit-in-the-pose-it-was-made-in)): a hole in one that was swinging, or lay in
  a third way, can be off, or missing, for a player who sees the character later. In a game a player hosts, that player's
  own game says how the cloth hung.
- **A second game joining a listen server**: not run. It would take two path-traced games on one machine (the host
  needs the package's Lua, which the loader mounts only in RTX starts, and the joining game needs RTX to paint). A game
  that joins goes through the same steps as one that sees a character come back into sight, which the PoC ran: a new
  instance, a request, the server's answer to that player alone, the replay.
- A corpse that only exists on one game (the default `ai_serverragdolls 0`) keeps the holes of the hits that game
  received: a player who joins after the death does not see that corpse at all, and holes off and on lose its holes
  (the server has no log for it). **It takes no new ones**: every hit comes from the server, whose traces do not know it.
  The Corpses setting does something only with the game's **Keep Corpses** on; its tooltip says so since the review before
  the merge. Painting shots at such a corpse from each game's own trace was not built.
- `ai_serverragdolls 1` set from the server's Lua half a second before the kill still gave a client-side corpse in the
  PoC; the second run asked GMod for a kept corpse with `SetShouldServerRagdoll(true)` instead.

## A hit in the pose it was made in

The first build of this phase traced a hit of the log from the bone it had struck, where that bone was by then: on a
corpse saved and loaded, three of its six hits made holes again, as cloth that several bones move is not where one bone
says on a body that has moved. The user's "Yes, build it" of 2026-12-21:
[ADR 0451](../decisions/0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md). This part changed the
natives; the runtime and the loader are as they were.

- **Server** (`damage.lua`): the log keeps the pose of each hit, the bones the server has set up beside the carrier's root
  and which way was up, one pose for hits on a body that has not moved; the newest 16 went with a log, a copy and a save
  until the review before the merge.
- **Natives** (`damage.cpp`): such a hit is traced on the character as it stood then. The model is evaluated on the kept
  carrier pose and only the vertices near the shot are skinned to it.
- **The word of the game that painted the hit as it happened**: the shot and where its hole's ragged edge begins, how deep
  its cut began or that it cut nothing, how far its hole reached, and the bones under it, up to 124, all beside the
  body's root. Each game keeps it for its own repaints; the host's game tells its server, whose logs, copies and saves
  carry it. A later trace puts the shot and the bones there, begins the cut at that depth and leaves out cloth on physics
  bones the word does not name.
- **Without that word**, hair and clothing the physics moves take the shape they have now or at rest, whichever hung under
  a gravity nearer to the hit's (rest only when clearly nearer), and what the shot meets there decides.
- **The hole limit** repaints nothing by tracing any more: each shot remembers its texels, and the kept ones go into the
  new masks as they were.
- **Gone**: phase 3's queue for hits on characters still loading; their log brings those hits.

What each piece brought back in the PoC (gm_construct, the public build, the character the add-on comes with, bullets fired
one by one; a hole's likeness is its newly cut texels, live against painted again):

| Run | A repaint went by | Holes that came back |
|---|---|---|
| 1 | the server's pose, cloth by the guess | 7 of 10 on a corpse hit while it stood; the three in the skirt missing |
| 2 | and the physics bones under the hole | 7 of 7, alike .85-.99 |
| 3 | and the shot and every bone; the edge begun at an axis of the world | 17 of 17, .46-1.00 |
| 4 | the edge begun at a direction of the body | 90 of 90 (holes off and on, laid down, turned, saved and loaded), .99-1.00 but for two of .84 and .73 |
| 8 | and the depth its cut began at | 90 of 90, .97-1.00 |

**The two of run 4 that differed** were shot into a crumpled skirt. A program outside the game
([the add-on's own character](../../packages/model-hotloader/README.md) on a carrier thrown about, her clothing's physics
running, thousands of shots at random places and angles, each painted live and again from its word, the masks compared
texel by texel) showed what the game's counts could not: every vertex under a hole stood within .01 units of where it had
been drawn, but in about 1 shot in 40 the line of the shot, traced again, passed the rim of the cloth or of a fold by that
hundredth of a unit and met the next layer, or nothing. (It was not the snapshot: the drawn vertices and the bones a word
is made from come from the same matrices of one `Instance::publish`; nor the skinning, `skinPosition` against the AVX2
path; nor a late word, both had theirs in the save.) Run 4 did not record how deep those two cuts began, so that this is
what happened to them is a conclusion, not a measurement; the second was also shot after the hole limit had taken older
holes. Since the word says how deep the cut began, nothing is looked for:

| 4,477 holes in swinging clothing | under .95 alike | elsewhere or missing | mean |
|---|---|---|---|
| the cut looked for again | 110 | 37 | .982 |
| begun where the word says | 5 (.915 at worst) | 0 | .994 |

**A crash found on the way** (run 6): a probe that cleared the character and shot her again at once ended the game at the
third shot, writing to address 0 in the vertex upload. The renderer keeps a damaged part's vertex buffers by a revision of
its triangle list, and the revisions were counted per damage record, which a clear throws away: the next hole's list came
as revision 1 again and was written into the buffers of the last one, where a longer list ran past their end. It was in
phase 2's code. Revisions are now counted across all records; the same probe then ran through (34 times cleared and shot,
some 100 times cleared and painted again), and runs 8 and 9 ended without a crash too.

**Run 8, the final natives**: 30 bullets, 22 holes, on a citizen that became a corpse and on a ragdoll standing, laid down,
and turned; painted again after holes off and on, on the ragdoll laid down and turned back, and from a save. All 90
repaints put the hole into the same parts, no hole appeared that had never been, alike .97-1.00, mean .997. (The .97 is a
hole shot after the hole limit had taken older ones it overlaps, so it had more to cut then.) A repaint took 2.5-3.4 ms on
average in run 4, 14.5 ms for a hole across a dense ornament (15,000 vertices); run 8's times are no measure, as the
machine was compiling. As many masked draws as bound ones but for three: a clear destroys its masks at once, and draws
already queued then named one that was gone; they are drawn whole, as the clear wants.

## The code review and what it changed

An independent review of the whole feature (an Opus subagent, read only) found the crash above on its own and, beside it,
twelve things, each checked in the code before it was changed:

| Finding | Now |
|---|---|
| A hit as it happens was traced from the game's bones of the moment on the pose drawn last, which is behind them for anything that moves (run 9), and up to .2 s for a character out of view: beside its hole, or nothing met | the natives take the shot from its bone as the drawn pose has it (`drawnShot`) |
| A later hole larger or deeper than the painted one had straight edges: cloth on bones the word does not name was left out | the word says how far its hole reached; past that those bones are not taken for out of the way |
| Every character shown while the holes were on stayed in memory until the game ended (the worker that builds its chunk index kept it) | the worker lets go of the model |
| An explosion beside a crowd painted all its hits in one frame | 4 ms of them a frame, the rest in the next ones |
| A mask the runtime refuses: the hit counted as painted, and a rebuild lost the part's holes | the hit comes again with the next log; the part keeps the mask it has |
| Eight logs of up to 50 KB each could go to one player in a tick | one after another, at 128 KB a second |
| **Clear bullet holes** did nothing on a player's character, nor on a corpse only this game has | both are cleared |
| A copy with a word the natives cannot read lost the hit | the word is dropped, the hit stays |
| Hits and clears went to players who see the point that was hit, not to all who have the character | hits go to every game that has it, clears to everyone |
| A body that stands in for a character (the Dynamic Active Ragdoll) and the character it gives back did not share their logs | they do, merged by serial |
| "ShortHair" counted as clothing (shorts) | hair |
| Serials went round after 65,535 hits | 32 bits |

Left as it is: the body copy that mirrors and shadows show in first person has an instance of its own and gets no holes.

- **C++ checks** (`mmdhl_damage_tests`): 547, on made-up meshes, on a body skinned by hand and, new, on a real character
  of the test models on a moving carrier (live, then from its word and pose). 31 mutations of `damage.cpp` each fail a
  check. The other native tests pass but `character_import_worker`, which needs a script this copy does not hold and failed
  the same before this work.
- **Lua under LuaJIT**: the five scenarios with stand-ins for the review's cases; 44 mutations of `damage.lua` each
  fail one.
- **The Python half of the gate**: the conventions and all 3,078 tests of `tools/tests` pass. They had not run whole since
  phase 2, and showed 13 texts of phase 3 that are rightly the same in another language ("512 × 512", "Ragdolls" in
  French) missing from the list of reviewed ones (`tools/addon_i18n_unchanged.json`), now in it. The loader's C++ tests
  and the skills' own were not run.
- **Run 9, the review's points in the PoC**:
  - *A character that moves* (to and fro at up to 180 units a second, turning, drawn every frame): 45 bullets, all met the
    body from its drawn pose; the same shots from the game's bones of the moment landed 2-2.6 units beside (the median, up
    to 10) and 6 of them met nothing. On a character that stands still the two are the same shot. (Behind the camera the
    character was still drawn every frame under RTX, so the ten poses a second of one out of view were not reached.)
  - *Who has a character*: a barrel put to 40 places of the map; `player:TestPVS(entity)` agreed with what the client had at
    all 40, the test of its point alone, as before, at 35.
  - *An explosion beside six characters*, 36 hits: all in one frame the slowest frame was 62 and 108 ms, at 4 ms a frame 42
    and 43 ms, the holes there within .18-.33 s.
  - *Six logs asked for at once* (12.5 KB for 64 hits, 2-4 KB for 24) went out one after another and were painted within
    .5 s.

## The review before the merge

The user's "Review and merge all items" of 2026-12-21: five reviewers read the branch (that off is off, the runtime patch,
the tests and claims, the Lua against a hostile client, the natives), a sixth judged their findings against the built
modules, and what held in this feature's files was fixed before the merge
([ADR 0453](../decisions/0453-bullet-holes-before-anyone-turns-them-on.md)). The runtime patch's findings and its cost with no
mask set are settled at the merge, not here.

| Finding | Now |
|---|---|
| 13 archived console variables would have saved today's untried defaults in every player's files | none is archived; what somebody changes is kept in a file of its own until it is back at its default |
| Off was not inert: seven server hooks, a client hook and a timer, a networked flag on each kept corpse | nothing is installed while it is off; the server tells its clients when it turns; the flag is gone |
| Only the newest 16 poses went with a log; on a body that moves the older hits went by the old method, and nothing said so | a word that names every bone under its hole needs no pose; 48 KB of words and poses a log, 64 poses of a citizen |
| A player's ragdoll lost its log at the first request: the server gives it no character | a log stays with an entity that carries none |
| Fingernails tore, and the faces and hair of characters whose every part carries an outfit's name | the last word names a part; the words read off a library |
| **Clear bullet holes** answered every client at any rate, with the switch off too | for characters with hits, two a second for each player |
| Hits waiting for a frame had no end, and those of characters gone searched every entity each | no more than a character may have holes; one look for all of a character's |
| **Clear all holes** was undone when a character came back into sight | cleared for good, for everyone from the host |
| With the Dynamic Active Ragdoll each shot at the body counted for the hidden character too | the body's alone |
| A whole log went out at every return into sight | what came since; poses and words put into bytes once |
| One large hole, or one bullet on a part that repeats its texture, could stop the game for a second | each texel once a shot, cells for fine textures, an end to what a shot looks at, damage counted up to 180 |
| `TestPVS` for every hole and player; every traced bullet's damage worked out twice | once a tick for a character; not again |
| Protected players lost their clothing | spared on a server |
| Logs at 128 KB a second whatever the connection | the next as the last arrived |
| The right-click entries ignored the add-on's language | they follow it |
| A table of prepared instances never emptied | one record an instance, dropped with it |
| Past 24 MB of remembered shots the hole limit's rebuild dropped most holes | a rebuild that would lose one leaves the masks as they are; a shot takes a third of the room |
| Shots missed parts drawn with a bone scale | the boxes that sort out triangles are scaled too |
| Tests that could not fail, and claims: players and corpses as targets, the announcement test's missing file, the C++ test's command, corpses each game makes | tested, or said |

Three findings did not hold. An NPC from a save does store its holes again: the mark of its copy hook would come back without
the hook, but `persistence.lua` takes every field that begins with `MMDHL` out of a character's copy, so it never does (the
marks had moved from a field to a table before that was seen; the table stays, as it also knows an NPC pasted in the same
session, which gets the function). A log that waits for a slow connection delays other messages and disconnects nobody; logs
go a piece at a time all the same, so that they delay them by one log at most, and without a timer. And
an archived setting's default can be moved once when it changes, as the finger settings' were; these are not archived all the
same, so that nobody's files hold a default nobody has tried, or the names of a feature nobody has announced.

**What a hole cost.** The reviewer of the natives found characters on which one .357 bullet stopped the game for .05 to
1.6 s, the sixth one of 2.9 s (28 million texels asked for 280,000 different ones), and the measurement for the damage limit
had found the same before their reports came. A mask is 512 texels wide whatever the part: a buckle that fills its texture
has texels ten times finer than a hole's edge needs, and lace that repeats its texture a hundred times asks for each texel a
hundred times. The add-on's own character, whom every run of phases 1 to 4 shot, has neither. 95 characters of the user's library (files read only, none named), twelve shots each at random places of
their cloth, 512 masks, the committed natives and these at the same places; milliseconds the thread itself was on a
processor:

| Hole | | A character's mean hole: median, 90 %, most | Its slowest: median, 90 %, most | Characters with one over 50 ms, 200 ms, 1 s |
|---|---|---|---|---|
| 0.6 units (7 damage) | before | 2.6, 89, 386 | 9.7, 448, 1,187 | 19, 16, 6 |
| | now | 1.2, 4.3, 6.7 | 3.2, 16, 24 | 0, 0, 0 |
| 1.1 units (25 damage) | before | 4.1, 107, 373 | 12, 932, 1,223 | 24, 17, 6 |
| | now | 1.8, 5.1, 10 | 4.2, 19, 23 | 0, 0, 0 |
| 3 units (180 damage, the most that counts) | before | 14, 207, 745 | 33, 1,184, 2,952 | 41, 21, 11 |
| | now | 6.3, 14, 36 | 13, 31, 58 | 2, 0, 0 |

Where a part does not repeat its texture the holes are the same texel for texel but for a few on an edge (.9987 alike at
worst over 320 shots). On the five characters whose parts repeat theirs most, they are .975-.997 alike on average up to 2.5
units and .86-.98 at 6 units, where a hole takes 20-44 ms on average and took 0.4-1.4 s: a cell of the mask is cut whole, and
past four million texels a shot goes no further.

**An older hit by its word alone.** The add-on's own character outside the game, every limb bent at random and her
clothing's physics running, 1,490 holes painted again when she stood otherwise: with the pose and the word .994 alike on
average, by the word alone the same, by the pose alone .32, by neither (phase 4's first build) .16.

**Tests.** 912 C++ checks (`mmdhl_damage_tests`) and 60 mutations of `damage.cpp`; six LuaJIT scenarios, one of them for
the switch off, and 114 mutations of `damage.lua`; every mutation fails a check. (Four of the native ones got past at first:
nothing had looked at the ragged edge all the way round, nor at the boxes of a character drawn with a bone's scale. Both
have a check now.) The native suite: 44 of 45, `character_import_worker` needs a script this copy does not hold;
`physics_profiles` missed its time limit once on a machine at full load and passed three times on its own. The 108 Python
modules that read what changed (1,073 tests, 10 skipped), the conventions and the package inputs' indexes. The full gate is
for the merged tree.

**In the PoC** (the public build, gm_construct at 1280x720, `mat_queue_mode 2`; three launches of one probe with the same
results, the last with the natives as committed, and one more for the player):

- **Off**: no hook, no timer and no kept file in either realm; a bullet made no hole and no entry in a log. On: seven hooks
  on the server, a hook and a timer on the client; a setting changed was in the kept file, and put back it was gone. Off
  again, nothing was left. After the game had closed, neither `cfg/client.vdf` nor `cfg/server.vdf` named the feature.
- **More poses than a log held before**: 26 bullets with the ragdoll bent another way for each. Holes off and on again: all
  20 or 21 holes back on the parts they had been on, none that had not been there, .991 alike at least and .997 on average.
  Of 26 hits one needed its pose, in the other launches none.
- **A player with the character**, killed: 2, 3 and 5 holes on their ragdoll, the same ones from its log after holes off and
  on, and none in the next life. In the launch of its own 42 bullets came at the player from the front, the side and behind,
  at every height; the 22 whose trace met the player were all in the log with the bones they had met, and made 15 holes.
- **An NPC saved, loaded, shot, saved and loaded again**: 3 hits in its log, then 5; 2 holes, then 4.
- **Clear all holes**: both characters whole, their logs gone, and nothing back after holes off and on.
- **Hits of 1000 damage**: 4-6 ms, a hole of three units. Every masked draw was bound (55,294 in the last launch), none
  stale.
- **Which hook comes first**: `PostEntityFireBullets` for every bullet or pellet, then `EntityTakeDamage` once
  ([RESEARCH.md](../RESEARCH.md) said the reverse and is corrected).
- The first launch's four pictures were black: the runtime still showed "Compiling shaders (1 remaining)" at its end, five
  minutes after the map's start, while a build kept every processor busy. The same package's next launch had its picture
  in the first minute, and so had the others.

**Still open**

- Cloth the physics moves on a dedicated server (no game's word there), a second game joining, weapon bases with their own
  bullets: as in the limits above.
- The Bullet holes sub-tab and its section on the Utilities page show in every language while the feature is off: the user
  needs them to try it.

## The merge

On 2026-12-22 `int1222`, the branch `main` holds since that day, was merged into `issue41-plan`.

- **The natives, built from the merged sources.** Both sides had changed them (there: packed models under Wine,
  [ADR 0379](../decisions/0379-garrys-mod-under-proton.md), and nothing of a module's state held while Lua may run,
  [ADR 0454](../decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)), so neither side's four binaries held
  both. The sources merged without a conflict; `bullet-damage.patch` applies after `lua-safety.patch` and gives `mmdhl/` as
  it is. 46 of 47 native tests pass, `damage`, `draw_scope` and `windows_packed_models` among them;
  `character_import_worker` needs a script this copy does not hold. `secondary_async` is one of the 46 with a word: it paces
  240 frames a second in real time and allows no jump between them, so on a computer at full load 6 of 20 runs failed, while
  every undisturbed one gives the same number.
- **This feature's bindings keep to ADR 0454**: each works its answer out and pushes last. `DamageParts` had held the
  model's shares while it pushed.
- **The runtime patch is 0152**, on 0151, with the two findings of its reviewers that concerned it: a new mask's smaller
  images are written whole, and masks stand outside the textures the texture budget counts as its to release.
- **Checks**: the 114 Python modules that read what the merge changed (1,129 tests, 11 skipped), the package inputs' indexes,
  and the conventions but for one complaint, the runtime's record, which its rebuild answers.
- **The finished package in the game** (gm_construct in the copy of the public build): switched off, no hook, no timer and no
  hole; switched on, 22 of 22 holes back on the same parts after off and on, .998 alike; the player's own character, its
  ragdoll and that ragdoll's log; hits of 1000 damage in 13 ms at most; 35,392 of 35,402 masked draws bound. The probe's NPC
  got no character this time, so saves were not run again.
- **The runtime patch's cost with no mask set**: the package before (runtime 0151) and this one at the same moment in two
  copies, twice, the copies exchanged, with the 3D skybox's room drawn in both: this one was the faster in both runs. No loss
  shows; a difference below some percent would not show either.

## Next

The user's trial: `mmdhl_damage 1`, or **Bullet holes** in the library's Physics & Performance tab. A changelog line, the
defaults they choose and the announcement come after it.
