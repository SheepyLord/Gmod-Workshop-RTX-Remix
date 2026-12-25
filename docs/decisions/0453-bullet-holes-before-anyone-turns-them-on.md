# 0453. Bullet holes before anyone turns them on

- **Status** Accepted 2026-12-21, merged on 2026-12-22 and shipped off until the user has tried it, with the feature's
  other records, on the user's "Review and merge all items" of 2026-12-21: the feature goes into `main` as it is, off by
  default and not announced, and what a review of the branch found is fixed first. The user's decisions of 2026-12-20
  hold: Model Hotloader characters only, clothing and accessories tear by default, off and not announced until the user
  has tried it.
- **Amended by** [0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md): on by default and
  announced (2026-12-24).
- **Scope** The Model Hotloader's `mmdhl/damage.lua`, `damage_ui.lua`, `i18n.lua`, the seven catalogs and its natives
  (`damage.cpp`, `damage.hpp`, `module.cpp`). No loader change, no changelog line. It changes what
  [ADR 0444](0444-bullet-holes-painted-by-the-hotloaders-natives.md), [ADR 0448](0448-bullet-holes-from-the-games-hits.md),
  [ADR 0450](0450-bullet-holes-for-later-players-corpses-and-copies.md) and
  [ADR 0451](0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md) say where it names them.
- **Report** [issue41-phase4-report.md](../handover/issue41-phase4-report.md#the-review-before-the-merge).

## Context

- Five reviewers read the branch before its merge: that off is off, the runtime patch, the tests and claims, the network
  against a hostile client, and the natives; a sixth judged their findings against the built modules. Those that hold in
  these files are what this record answers; the report names the three that do not.
- **The game keeps every archived console variable**, changed or not, in `cfg/client.vdf` and `cfg/server.vdf`, and a later
  default never reaches a player who ran the old one (ADR 0298, ADR 0321, ADR 0436). The feature had 13, whose defaults
  nobody has tried.
- **A log held 16 poses.** An animated body has another one nearly every tick, so on one that moves only the newest 16 of
  64 hits were painted again as they had been; no test had shot more often than that.
- **One hole could stop the game.** A part whose texture repeats (lace, chains, fabric), or a buckle that fills its
  texture, has millions of the mask's texels under one bullet, each worked out for every copy. Of 95 characters of the
  user's library, shot twelve times each, 17 had a bullet's hole that took more than 200 ms and six one of more than a
  second; a reviewer found one of 2.9 s.

## Decision

1. **None of the settings is archived.** What somebody changes is kept in a small file for each realm
   (`data/mmd_hotloader/damage_server.json`, `damage_client.json`) until it is back at its default, and the file goes with
   the last of them. A default can change until the feature is announced, and after.
2. **Off is off.** While `mmdhl_damage` is 0 there is no hook, no timer and no message; clients read the switch once when
   they join, and the server tells them when it turns (`D.SetActive`). Off also makes every character whole; on again
   brings the holes back from the logs, but a player's, whose lives nobody counted meanwhile. What a corpse is to the
   settings is kept on the server, not sent as a networked flag.
3. **A word that names every bone under its hole needs no pose** (ADR 0451 said the newest 16 hits keep theirs). The natives
   put the shot and those bones where they were and leave out every triangle on another bone. A log and a copy hold the
   newest hits' words and then the poses of hits without such a word, together 48 KB: 64 poses of a carrier of 57 bones,
   29 of one of 127. A word that names some of them, or one by another rule, finds its hole among the bones it names.
4. **A game keeps what it was told of a log.** It asks with the log's number and the serial it has it up to, and is sent
   what came since; a log whose past changed (a corpse's, a body's given back) has a new number. Poses and words are put
   into bytes once. A player is sent 16 KB at a time, or one longer log, and more as their game says one arrived: their
   own connection sets the pace, not 128 KB a second.
5. **What a frame has no time for waits in turn**, a character at a time, each with no more hits than it may have holes; a
   character that is gone takes its hits with it.
6. **A hole takes time by its size alone.** Each texel is asked for once a shot; a part's mask is painted in cells of up to
   8 by 8 texels where its texture is finer than .03 units on all but a twentieth of its surface (the mask the ray tracer
   reads stays 512 or 1024 wide); past four million texels looked at, triangles are only listed as damaged. A hit's
   damage counts up to 180 (3 units at the default size), whatever a copy from anywhere holds.
7. **The last word names a part.** Of the words for clothing and for a body in a part's name, the last one decides, but for
   words of limbs ("Body_Belt" is a belt): fingernails (指甲 holds 甲, armour), the skin under clothes and the faces of
   characters whose every part carries an outfit's name stay whole; gloves, earrings, hairbands and leg rings tear. The
   words are those of the 23,894 parts of the user's library, in their languages and scripts.
8. **Players others cannot hurt keep their clothing** on a server (god mode, `PlayerShouldTakeDamage`); in single player a
   god's tears like anyone's.
9. **Clear all holes is for good**: in a game the player hosts every log is emptied, for everyone, copies and saves made
   later too; another player's own screen forgets the hits up to that moment. The right-click clear answers only for a
   character that has hits, a few a second.
10. **A character a body stands in for** (the Dynamic Active Ragdoll) takes no hits of its own: they are the body's.

## Evidence

- Each point has a test that fails without it: 114 mutations of `damage.lua` and 60 of `damage.cpp`, each caught.
- **The word alone** (a program outside the game, the add-on's own character with every limb bent at random and her
  clothing's physics running, 1,490 holes painted again after she had moved on): .994 of the texels in common on average,
  the same as with the pose, none missing, four under .95. By the pose alone .32, by neither .16.
- **A hole's cost** (a program outside the game, 95 characters of the library, twelve shots each at the same places before and
  after, 512 masks): a character's slowest hole of 1.1 units (a hit of 25 damage) took 12 ms for the median character, 932
  ms at the ninetieth percentile and 1,223 ms at most; now 4.2, 19 and 23 ms. One of 3 units (180 damage and more) took
  2,952 ms at most before and takes 58 ms now. On the five characters
  whose parts repeat their texture most the holes have .975-.997 of their texels in common with the ones painted before up
  to 2.5 units and .86-.98 at 6, elsewhere all of them but a few on an edge.
- **In the PoC**: see the report.

## Consequences

- A player's trial of the settings survives a restart; nobody else's computer holds any of them.
- On a dedicated server no game's word reaches the log, so its hits go by their poses, and the cloth the physics moves by
  the guess of ADR 0451's point 5, as before.
- A part painted in cells has a hole's edge in steps of at most .03 units (half a millimetre).
- A hole on cloth that repeats its texture shows in every copy within the triangles the shot reached, as before.
- Corpses take holes only while the server keeps them (**Keep Corpses** in the game's NPCs menu); the setting's tooltip
  says so now. A corpse each computer makes for itself keeps the holes its character died with.

## Alternatives

- **The archive flag dropped and nothing kept**: simpler, but the user would set everything again at every start of a
  feature they are to try.
- **A version number and one move of old defaults**, as the finger settings have (ADR 0436): it leaves the untried values
  in every player's files.
- **More poses in a log**: 741 bytes each, where the word that makes most of them needless takes 320.
- **Smaller masks for fine parts**: the runtime takes 512 and 1024 texels only, and one of eight by eight cells costs no
  more to draw.
- **A hole split over several frames**: with its cost bounded the longest a bullet makes is one frame's hitch.
