# 0531. Life and feelings of imported characters

- **Status** Accepted 2026-12-24, in the round "alive": EEER, the user's own add-on for the game's models, built into
  the package for the Model Hotloader's characters. What comes after a deadly hit is
  [0564](0564-the-last-moments-and-what-is-left-of-a-body.md)'s, its stages
  [0576](0576-four-stages-from-life-to-death.md)'s; under water [0565](0565-ragdolls-can-drown.md).
- **Scope** The Model Hotloader's `mmdhl/life*.lua` (new), its settings page and right-click menu, the seven catalogs.
  Package only. The motion is made in the natives ([0537](0537-the-life-of-a-character-is-made-in-the-natives.md)),
  the sounds are [0539](0539-imported-characters-are-heard.md)'s, a ragdoll's muscles
  [0532](0532-muscles-for-ragdolls-inside-the-dynamic-joints.md)'s.

## Context

- EEER (Enhanced Entity Animation and Expression Response) writes flexes and bones from the server, about 16 times a
  second, guesses names of controls (wrong on a quarter of the user's characters) and uploads the whole body for each
  changed weight.
- An imported character's face is drawn by our natives, which know every model.

## Decision

1. **Facts over the net, faces on the screen.** The server keeps one mind a character (`life_model.lua`) and tells
   clients what happened and how the character feels; the natives of each client make the motion. Five networked
   numbers a character, sent only when they change, and one message a tick for all events (at most 24 of 14 bytes).
2. **A mind of arithmetic.** Pain that comes twice, fear by temper, starts that wear off, relief, drowsing, looks by
   what is new, small acts that never repeat, one voice at a time, trust that is lost with a blow and comes back in
   minutes. Two who stand together glance at each other, also side by side (up to 105 degrees off the front), the
   first time some 5.5 s after they came to stand there. No call into the game, so tests run whole evenings of it. A
   smile belongs to a look and goes with it. A sound nobody asked for comes once in 40 to 90 s at most, and never
   where more than three are awake together.
3. **One owner.** `mmdhl.life.Owns(ent)` answers for everybody else; the Workshop's EEER asks it (from its version of
   this round on) or is asked for by wrappers round the functions it enters by. What concerns a player as a player
   (death camera, steering the own dead body) stays EEER's.
4. **One mind through every body**: NPC, the body that stands in for it, corpse; a player who comes back to life has a
   new one. Copies and saves keep seed, temper, voice and whether a ragdoll sleeps.
5. **On by default**, for everybody, with one switch; nothing exists of it while no character is there.
6. **Respect**: pain is seen and passes; after a deadly hit a few quiet seconds at most (a slider, seven seconds
   unless it is moved, 0 switches it off).

## Consequences

- The importer's dances no longer switch EEER's settings off for the whole map when the dancer is ours.
- A tool that poses a face, eyes, bones or freezes a ragdoll keeps it.
- A character with a voice of its own does not say the game's lines: it answers with a small sound of its own by what
  the line is about.
- On a server the host and admins choose a model's voice and temper, a guest only those of a character they may touch.
- New facts are added on the server alone (`Life.Happen(ent, kind, strength)`), new motion in the natives alone.
- None of its settings is archived; what somebody changes is kept in files of its own, as the bullet holes' are
  ([0453](0453-bullet-holes-before-anyone-turns-them-on.md)). A few that somebody had changed in EEER are taken over
  once: floating, the reference mass, how long pain lasts.
- Not taken from EEER: death motions, running on after death, head-shot sequences, stiffness after death, sway, its
  editor.

## Alternatives considered

- **EEER's own files with a filter for imported characters**: the same flexes and bones from the server, with what the
  context names.
