# 0321: Active ragdolls: every hit is the engine's by default, and the physics gun holds a character that keeps its feet

- Status: Accepted 2026-12-02. The user's report of 2026-12-02 on the fourth round
  ([ADR 0310](0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md)): "The round's result needs adjustment,
  currently it is very buggy.
  1. Where is the delirium-physics part? I don't see the character does anything in game when hit, just a minor body
     lean and return within a second. Where is the Delirium driven part? [...]
  2. The physics grabbing is strange, by point the physics gun to the character and not moving it, the character
     can't stand and instantly dropped to the ground, off from the behavior of round 3. It is making the leans, steps
     and resists behavior completely gone."
  And their word the same day on the first answer to the second point, a spring whose far end was led to the beam's
  end at a walk: "Looks good, further adjust the physics gun behavior, in physics gun grabbing, the character should
  more closely be grabbed by physics gun, which means that if the physics gun get moved too fast, the character can
  not keep up and could lost balance. The character's physics gun active location should be more attached to the
  physics gun."
- Amended by: [ADR 0533](0533-active-ragdolls-a-characters-own-muscles.md): what a character does in the beam, and how
  it dies there (2026-12-24).
- The instructions of 2026-12-02 from the rounds before stand: an experiment, for characters spawned while the
  switch is on, off by default, inert while off, not on the Workshop page, in the changelog or on the GitHub page
  until the user decides; and "push a passed version on your own judge".
- Supersedes two parts of ADR 0310: the flinch's default (its section 5) and, of "the physics gun holds the game's
  body" (its section 2), that every body the gun has hangs: a character on its feet now keeps its balance in the
  gun's hold.
- Package only: the Model Hotloader's Lua (`active.lua`, `active_drive.lua`) and three more tests of the module
  against the made-up game (`delirium/native/tests/hosted.rs`; the module's own source is unchanged, and it is built
  and stored again because its record covers its tests). No loader change, no new setting (one more console
  variable the game sets itself, `mmdhl_active_ragdoll_defaults`).
- Report: [active-ragdoll-round4-report.md](../handover/active-ragdoll-round4-report.md#the-users-report-on-the-round-and-the-fix).

## Context

Both points are things the fourth round added, and both passed that round's tests because the tests asked the wrong
question.

**The hit.** The round's flinch (a proposal of the third round's report, accepted with the others) leaves a living
character on its animation when a hit takes less than a share of its full health, and only turns its spine and
head for 0.62 s. Its default was 12 %. A pistol's bullet takes 5, an SMG's 4, a pulse rifle's 8; the game takes
three quarters off a hit in an arm or a leg; and a character has 40 to 100 health and more. So with the settings
as they come nearly every hit was a flinch, and the engine, whose reactions are what the feature is for, was reached
only by a burst or a heavy weapon. The round's test shot a character of 40 health with 6, just over the share. And
the game keeps an archived console variable's value whether or not anyone changed it (`cfg/server.vdf`): every game
that ran the fourth round has 12 kept, and a new default alone would not reach it. The first PoC run of this fix
still read 12 from the PoC's own `server.vdf`: a soldier hit in the leg by an SMG leant and walked on.

**The gun.** Until the fourth round the gun pulled the engine's own body by a spring, and a living character taken
by the gun kept its balance: it leant, stepped after the beam and pulled back. The user's fourth-round point was
about what came after, a body dragged through the air: "too active and unstable, or might even feel too light". The
round answered with one hold for every case: the game's physics holds the body aimed at and the engine is told to
hang as one that is carried (`D.Held`), which stops every behaviour, the balance with them. A character on its
feet dropped the moment the beam touched it. The round's test took a character, swung the beam aside and up, and
checked that the body "hangs and is carried".

The first answer gave a character on its feet the spring back, and tamed it: with the spring's end at the beam's, a
turn of the gun that put the beam's end 2.5 m aside threw the body (its chest at 10 m/s, its hips 0.7 m off the
ground, in the module's trial against the made-up game with joints), so the spring's far end was led to the beam's
end at a walk and held to 6 inches ahead of the point pulled. In the PoC a character so held stood, stepped after
a beam drawn aside and never fell; and it walked after the beam at its own pace however fast the gun went, with
the point the gun had up to a body's length from the beam's end. That is what the user's second word is about: the
point is to be on the beam, and a gun that goes too fast is to cost the character its balance.

## Decision

### 1. Every hit that counts is the engine's

`mmdhl_active_ragdoll_flinch` is 0 by default: a hit that counts (`mmdhl_active_ragdoll_min_damage`, and the choice
of which hits take a character over) hands a living character to the engine, as in the third round, and what the
fourth round added to a takeover stays: it lingers with its hand on the wound, a hit limb stays weak, a badly hurt
character stays down. The flinch is still there for a player who wants light hits to leave a character on its
animation; its row, its texts and its code are unchanged.

A game that kept 12 is moved to 0 once, at the server's load, as the collision joints moved an old default in ADR
0298: `mmdhl_active_ragdoll_defaults` (archived, set by the game) records the version of the defaults the settings
were moved to; while it is under `M.DEFAULTS_VERSION`, each setting of `M.OLD_DEFAULTS` that still holds its old
default is set to the new one. A value set after that stays, and so does a value that was never a default (a
player who chose 20 keeps 20).

### 2. The gun holds the point aimed at on the beam's end, and a character on its feet keeps its balance

- **One hold, the game's.** Whatever the body does, the game's physics holds the point the beam took on the beam's
  end: the body it is on is given, each tick after the engine's word, the velocity that takes the point there (14
  of the way a second) and half the spin it has, as the fourth round held a carried body. The rest of the body is
  drawn along by the game's own joints with the weight the engine's parts have. There is no spring for a driven
  body any more.
- **On its feet the character keeps its balance** (the engine balancing, the hips between 0.75 and 1.3 of standing
  height over the ground): nothing of the engine's behaviour is stopped, and the engine learns of the hold as it
  learns of anything the game's physics does to the body. Held still it stands. Drawn along it leans and steps
  after the point. When the beam goes faster than it can step, it loses its feet: against the made-up game with
  joints a body kept them with the beam's end going at up to 2.5 m/s, the point within 20 cm of it, and lost them
  at 3 m/s and more and at a flick of 2.5 m.
- **A pace it has a chance at.** While the character is on its feet the point is taken to the beam's end no faster
  than 200 inches a second (a sprint, 5 m/s); a carried body's goes at the hold's own most (1200). At the hold's
  own most a flick of 2.5 m threw the standing body, its chest at 16 m/s and its hips 0.9 m off the ground; at 200
  it is drawn off its feet, its chest under 5 m/s. A body just taken off its feet keeps the slower pace until the
  point has caught up with the beam's end (within 6 inches, or two seconds on), so it is not whipped there as it
  goes limp.
- **Along the ground the point is on the beam; up and down a character on its feet is the engine's.** The beam's
  end keeps its height as the gun turns, and the ground does not: in the first PoC run of this hold a character
  drawn across a dip of 5 inches was lifted off its feet, hung there with its feet off the ground and never found
  them, and one drawn up a slope was pressed into it. Holding the point at the height the character's standing pose
  gives it instead (the next version) had the character of the package as built stand with its feet 3 inches off
  the ground, and taken for lifted as it walked: the pose is the model's, the body stands where the engine's
  balance and the game's floor put it. So the hold sets the point's velocity along the ground only, and up and down
  the point keeps the engine's word: the character stands, steps and stumbles at its own height. Only when the
  beam's end has been raised or lowered since the gun took the character by more than a band (6 inches, or two and
  a half degrees of the gun when that is more) does the hold take the point up or down, by what is over the band,
  from where the point was when the beam went beyond; back within the band the height is the engine's again. A
  tremble of the gun is nothing. A carried body's point is on the beam's end in height too.
- **Not by its hips.** The hips are the engine's root: what the game's physics does to their turn turns the whole
  character. A character taken by a point on its hips as it crouched (an NPC picking a weapon up) stood up, turned
  about that point and hung upside down within a second, and a body carried by its hips swung with twenty times the
  energy of one carried by its chest (the module's trials). A character taken by its hips is held by the body over
  them, at the same point, standing or carried.
- **The body held weighs a fifth of the character** while the gun has it. A hand of a third of a kilogram carried
  by the gun was 1.2 m from the beam's end, the game's joints drawing it back to the body, and the body was not
  lifted; a character on its feet drawn by its hand had it up to 0.7 m behind. At a fifth of the body (about 10 kg)
  every body the gun can hold stayed within 0.11 m of the beam's end, standing or carried, and a carried body was
  lifted by whatever was held (the module's trials against the made-up game; in the run of the package as built a
  character carried by its hand lay on the ground with the hand 16 to 32 units under the beam). Its own weight
  comes back when the gun lets go, and with the rest when the engine does.
- **Off its feet it is carried**, as in the fourth round: fallen (the engine no longer balancing, or its hips under
  0.6 of standing height) or lifted (over 1.3: the hold lifts a body, and the engine's balance does not notice; a
  living character stands at up to 1.17 by the lift of its ground and the engine's stance, and at 1.12 one set on
  its feet by the gun was taken for lifted again and again in the run of the package as built)
  for 0.3 s, the character lets itself be carried and hangs from the body the gun has. Not in the first half
  second of a takeover: a character taken as it crouched stands up first. A body taken where it lay, or while it
  got up, is carried from the start.
- **Set down, it stands again.** A carried body whose hips are between 0.5 and 1.25 of standing height, with its
  trunk upright and slow, for 0.4 s, and at least a second after it was taken off its feet, gets a fresh agent
  standing where it hangs, as a body that got up does, and keeps its balance in the gun's hold again. That is also
  what happens to a character the gun drew off its feet, once the gun is still: it hangs by the point at the
  beam's end with its feet on the ground, and finds them. The fresh agent is needed: with the agent it had, a
  carried body set down kept its feet in about half the trials, and which half went by nothing one could tell;
  with a fresh one every time. One that falls again within 1.5 s has failed, and after two failures it is carried
  until the gun lets go.
- **Let go**, a character on its feet stands on and is handed back to its animation when it has stood steady; a
  carried one that could stand finds its feet the same way; one that could not breaks its fall, lies and gets up.
- A limp body, dying or put down, is held the same way and the engine is told nothing; a character that dies in the
  gun's hold is let go as it is. (The fourth round told a corpse to be carried and, let go, to balance.)
- The gun's other button freezes the body the gun has, standing or carried, and a reload at it frees it. The
  trigger that made the tie, still held, does not take the body again until it is let go: the game asks again at
  every tick a player fires at a thing the gun does not hold, and in the first PoC run of this fix a tie lasted a
  tick.

## Consequences

- The gun has one hold and two things a character does in it, with a rule between them that is looked at every
  tick. The numbers are constants in `active.lua` (`M.GUN_*`), not settings.
- Along the ground the point the gun has is on the beam's end to within what the hold's rate leaves (a fourteenth
  of the beam's speed in seconds: 4 inches at 60 inches a second), for as long as the beam goes no faster than the
  hold's pace. In height a character on its feet is where its own legs have it, within the band.
- A character on its feet can be pressed down, lifted and pulled off its feet by the gun; it is not thrown.
- A character tied on its feet stands with the body the gun had frozen in place; if it then falls it hangs from
  that body.
- The flinch off by default means a character is taken over by every hit that counts, also while it walks: what
  the flinch was proposed for is again as it was in the third round. A takeover that leaves the legs to the
  animation, with the engine moving the trunk and the arms, would answer both; it is not built.
- One more archived console variable, set by the game: `mmdhl_active_ragdoll_defaults`. Its first move is the
  flinch's; a later change of a default adds to `M.OLD_DEFAULTS` and raises `M.DEFAULTS_VERSION`.

## Alternatives not taken

- **The engine's spring for a character on its feet, its far end led to the beam's end at a walk** (the first
  answer, built and run in the PoC): the character never fell and the point was not on the beam. The user's word
  above.
- **The engine's spring with its end at the beam's** (the third round): thrown at a flick, and the point a foot
  and more from the beam under a steady pull.
- **The hold's own pace for a character on its feet**: thrown at a flick, as above.
- **A lower flinch share instead of none** (3 %, say): which hits flinch would then go by a character's health
  (3 % of 40 is one point), and a limb hit by a small gun would still be only a lean.
