# The Dynamic Active Ragdoll, round six: report (2026-12-03)

[ADR 0330](../decisions/0330-active-ragdolls-bent-elbows-a-level-head-a-look-and-a-face-of-its-own.md), after
[ADR 0325](../decisions/0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md) and the
[fifth round's report](active-ragdoll-round5-report.md). The user's message of 2026-12-03 on the fifth round:
"1. Fix the straight elbows in reactions too 2. Adopt the rpe addon, make the facial reaction and eye tracking
persistent on the character (like in reaction and physics gun grabbing), an uncomfortable / painful face should be
shown. 3. In reaction, the character always point their head down, this needs more variety". The rpe add-on is their
own Enhanced Entity Animation and Expression Response (EEER, Workshop 3667904171).

**Where it stands:** built, tested outside the game and in the PoC install with EEER, off by default, inert while
off. The head and its variety, the face and the eyes work in the game; the elbows hold their bend in the engine and
where the engine places the body, but in the body the game's physics moves (the default) the left elbow still reads
nearly straight: open, with what was ruled out. Nothing is said of it on the Workshop page, in the changelog or in the
README, by the user's instruction of 2026-12-02. EEER's code is not changed. On `main` as `25250677`, published to the
project's item as `0.0.0-dev.20261203205037+612cf80c` (the change note is the version line with the commit's neutral subject).
The gate: the 63 C++ tests, 2,604 Python tests and the conventions.

## What each point was made of, and what was built

| The user's point | What it was | What was built |
|---|---|---|
| Straight elbows in reactions | The arm a reaction has nothing for read 0 degrees for seconds: the arm left out of a wound grab (a shot in the other arm or a thigh), both arms in a blow, the arm that points a gun. A probe of the engine's joints read that elbow's aim at 0 with the muscle at full strength: the engine's reactions aim such an arm straight. Not gravity, not weakness | An elbow floor: every agent made upright has its elbows aimed no straighter than 16 degrees, after the engine's behaviours have set them (an edit of the engine's source at build time); an idle arm reads 12 to 19 degrees offline and where the engine places the body. **In the body the game's physics moves (the default) the left elbow still reads nearly straight: open** (below). An arm's bodies now keep the engine's own turn through small differences with the game's, which brought part of it |
| The head always down | In every shot reaction the head pointed 50 to 85 degrees down for the whole three seconds. The engine's shot reaction looks at the wound and at the shooter by turns, but a shot through its C interface was never told who fired: it looked at the wound alone. And the engine reads a carrier's neck as bent (its bind pose holds the head level over a neck bent forward, -0.34 rad), so its head looks came out 25 to 30 degrees low even at someone straight ahead | Every agent's neck and head joints recentred at the carrier's bind pose with the engine's own recentring; a shot's reaction told the agent's attacker (edits at build time); a look drawn at each hit: at whoever hit it, away from them, or at the wound alone (a citizen turns away more), told to the engine as its attacker before the reaction and every quarter second while the look lasts, with the reaction's turns between the wound and the other drawn per hit |
| EEER's face and eyes, persistent, a pained face | The body that is seen had what changed on its hidden NPC's face, so EEER's face for a hit came and went with EEER's own reaction (EEER hands a living face back), and nothing was left while the character lingered or hung in the physics gun; without EEER no face at all. EEER's eye tracking aimed the hidden NPC's eyes, the body's looked straight ahead. EEER has no way for another add-on to start one of its expressions | A face of the body's own over its NPC's (`active_face.lua`), for as long as the engine has it: pain while it staggers, lingers and lies hurt (more for a fresh, harder hit and less health), strain in the physics gun's hold, fear when carried off its feet, effort as it gets up, a dying face; it moves (swells, grimaces, breath, blinks) and goes as the picture goes back to the animation. EEER's faces come on top through the NPC as before. Its eyes look at whoever holds it in the physics gun, the place its hit's look is at, the one EEER's eye tracking aims its NPC at, or a player in front of it. Setting `mmdhl_active_ragdoll_face`, on |

## The engine's source: a fourth change

The build makes five exact edits before the C entry points are made to unwind, recorded in `tools/ci/pins.json`
(`delirium.edits`, each with the number of places it must find) and said in the part's notice:

- `elbow-floor` (`crates/delirium/src/nm.rs`, after the joints' holds): each elbow's aim raised to the floor the agent
  was given; `elbow-floor-c` (the C interface): `nm_agent_elbow_floor`, kept with the agent's holds under a name no
  mask has, and `nm_agent_recentre_from_incoming`.
- `recentre-at` (`nm.rs`) and `recentre-at-cm` (`crates/delirium/src/ragdoll.rs`): the engine's own `recentre_joint`
  and the joint frame it needs, at the turns a pose gives the parts instead of the turns they are in.
- `shot-look` (the C interface's three places a shot's hit is made): the hit carries the attacker the agent was given
  (`nm_agent_set_attacker`), as the engine's own shot task's does.

The first version of the recentring turned the parts to the bind pose for the length of the call and back. That woke
the body, and in the module's test a standing body the game hosts made one step's worth of motion (1.09 J, where the
test allows 0.5) 3.7 seconds later; recentring at the pose an agent is made in did not, and neither does the edit that
reads the turns from the pose. Recentring at the pose an agent is made in was not taken: an NPC whose head is turned
toward the player at the takeover would have that turn as its straight ahead.

## Offline

- **The module against the engine** (`delirium/native/tests/body.rs`, new: `the_elbows_stay_bent_and_the_head_looks_up`,
  with the rest and without it): the left arm when the left thigh is shot, 11.7 degrees on average and 3.8 at least
  (2.0 and 0.0 without); shot in the chest with the shooter 5 m ahead, the face within 35 degrees of the shooter in 15
  of 20 looks (1 without) and more than 30 degrees down in 5 (20 without); standing, the face 2.6 degrees from level
  (7.0 without).
- **Two tests that hung on one chaotic outcome**, asked differently, each with the reason beside it: the get-up test
  lays its bodies on their front and their back instead of pushing them over (the push that put a body on its back
  had moved from 130 N s to 180 and, with the recentred neck, to 260; near the edge the side it lands on changes with
  a few N s, with and without this round's changes), and the physics gun's yank is asked over 2.5 and 3 m at 6 m/s
  and at once, each way, all but one throwing the body (30 of 32 yanks of 2 to 4 m threw it in this build; 2.5 m
  forward at once did not).
- **The module's trials** (scratch, not kept), on a citizen's rig with its arms at rest, every case 6 s, a shot of
  154 engine health and 4 N s: see [RESEARCH.md](../RESEARCH.md) for the tables (the elbows' aims, the floor at 0,
  12, 16 and 20 degrees, the neck's zero and the head with and without the recentring and the attacker).
- **The Lua** (`tools/tests/hotloader_active_harness.lua`, new scenario `round6`, and the older scenarios where a look
  is now told: the aim's checks ask that no gun is pointed instead of that nothing is told; the hand on the wound is
  found among the overrides): the look's shares and times, the place away, the face's moods and weights (every one
  between 0 and 1, blinks now and then and none when dying), a soldier shot by a player looking at the player (told
  before the shot's reaction, unarmed, at the player's eyes, its middle first; told again where the player has gone),
  a pained face on the body and the NPC's where it has more, its eyes on the shooter in its eyes attachment's frame,
  the setting off (the NPC's face alone, exactly, and no eyes of its own), the look's end told, a citizen's look away
  (a turn of 60 to 120 degrees from the shooter), a look at the wound alone (nothing told), and a dead body's dying
  face for three seconds and then left as it is.

## In the PoC

gm_construct, the development build, EEER as a local add-on, the switch on with the settings as they come (the
game's physics moves the body: `drive` 1), pistol shots at the game's own bullet force. A scratch QA command read, a
tick apart, the body's phase and look, each elbow of the game's body and of the engine's own pose, where the face
points (its eyes attachment) and its angle to the player, the body's face morphs and its eye target; a debug build of
the module (never stored) also read each elbow joint's aim, strength and injury. Seven runs.

**The head.** A soldier shot in the chest (the look at the shooter, its gun pointed): the face 61 degrees off the player
0.3 s on, 19 at 1 s, 16 at 2 s, pitched 18 and 14 down. A citizen (timid) shot three times drew the look away: 84 to 147
degrees off the player. Shots in an upper arm and a thigh (at the shooter): 4 to 28 degrees off the player from the
first second, pitched 0 to 17 down. Held in the physics gun: 13 to 38 degrees off the one holding it, level (0 to -13).
Before this round the head hung 50 to 85 degrees down through every reaction.

**The face and the eyes.** Pain from the hit on (worried brows 0.2 to 0.4, the mouth's corners down, a grimace, a
squint and blinks, a breath through the mouth), with EEER's hit faces on top through the NPC (angry brows 0.66 in one
reading); in the physics gun strain (worried 0.5 to 0.6, the corners down 0.3 to 0.4, small pupils), and carried off
its feet fear (startled eyes 0.16, small pupils 0.3, the mouth open). Both are clear in the pictures: worried brows,
half-lowered lids and a tight mouth held; worried brows, open eyes on the player and a parted mouth lifted. The eyes
were aimed through the Hotloader's adapter every time (its eye driver "target"); EEER kept each waiting NPC's eye
target on the player throughout.

**The elbows: not fixed in the game's body.** In the engine the floor holds (the debug build read the left elbow's aim
at 0.28 rad, the floor, its strength 91, no injury). But in the body the game's physics moves, the left elbow read 0 to
3 degrees through every reaction, the engine's own pose too (the engine reads the game's bodies back each tick), even
where the engine aimed it 57 degrees bent for a hand on a wound; the right reached a wound after a second (70 to 110
degrees). The same cases with the body placed where the engine has it (`drive` 0) gave the left elbow 14 to 26 degrees
and both hands on a chest wound within half a second (99 to 143), as offline. Nothing else explained it: the hosted
bodies have no gravity already, a faster correction (`SETTLE_W` 1440 and 5000 degrees a second) and a stronger arm hold
in the engine (12 and 25) changed nothing, a plain ragdoll of the same model bends either elbow 50 to 72 degrees, and
the offline game with the carrier's arm inertia (25 times) keeps the floor. Letting an arm's bodies keep the engine's own
turn and spin within 6 degrees and 1.5 rad/s of what the game did (`ARMS`, in the module) brought the left elbow to 1 to
18 degrees and the right hand to a wound sooner: a part of it. What remains is how the game's ragdoll joint takes the
engine's bend, past what that tolerance covers.

## Not tested

The package as built (the runs used the development build); the user's own game and characters; a listen server
with other players; EEER with other settings; the face on a model without these morphs (by the code it goes without
them); a ragdoll brought to life (no NPC: its own face from what it had); a character's eyes at a mirror or for
another player's view (the eye target is the server's, as EEER's is).

## Known limits, and choices for a next round

- **The elbows of the body the game's physics moves** (above). A next round can read the carrier's elbow joint in the
  game (its axes against the engine's hinge, which way it lets a forearm turn) and either take the engine's bend
  along the game's own axes or place the arms where the engine has them while the rest of the body is the game's.
  With `mmdhl_active_ragdoll_drive` 0 the arms are the engine's today (the body is placed, as before the fourth
  round: props and the physics gun meet it less well).
- A look is a place for the engine's reactions; whether the head gets there is the engine's (its neck's limits, a hand
  on a wound pulling the shoulders round).
- The body's own face is built from the model's morphs; EEER's own presets are its own, and come on top only through
  the NPC.
