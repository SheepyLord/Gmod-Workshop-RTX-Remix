# 0537. The life of a character is made in the natives

- **Status** Accepted 2026-12-24, in the round "alive". Extended by
  [0566](0566-a-breath-one-can-see-and-a-body-that-is-no-doll.md) (a breath one can see, wetness by places, bodies
  that change hands).
- **Scope** The Model Hotloader's natives (`life.cpp`, `life_anatomy.cpp`, `life_face.cpp`, `life.hpp`), their
  interface [LIFE.md](../../packages/model-hotloader/source/LIFE.md). Package only. What a character feels, and when,
  is Lua's ([0531](0531-life-and-feelings-of-imported-characters.md)).

## Context

EEER, the user's own add-on for the game's models, moves faces and bodies from the server, some 16 times a second,
through flexes and bone manipulations. For an imported character that arrives coarse and dear: a lid shuts in 0.07 s
and gets one picture, names of controls are guessed, the same weight is a whisper on one face and a mask on the next,
eyes turned by one limit for all sink into the white or come through a lid, and each changed weight uploaded the whole
body.

## Decision

1. **Lua says what is true, the natives make motion.** Moods, looks, events and sounds go in when they change; breath,
   blinks, saccades, springs, tremor, weight and lips are made for every frame drawn, on the frame's workers, for
   whoever is seen.
2. **It lies over what is there** and writes into none of it: turns are put onto the pose the game gave before the
   skin, the hair and the clothing see it, weights are joined where expressions are expanded. Saves, copies and flexes
   never see them. What somebody else shows on a region of the face keeps that region; a hand that a tool has posed is
   left (Lua says so for a living body), and so are the physical fingers and the hands that an aiming animation poses
   round a gun.
3. **Faces are travel**, in heights of the iris, and each model is measured once by the thread that loads it:
   expressions by whole original names, how far each goes, how much of the eye it shuts, which side it moves (the
   names of left and right lie on one model in fourteen), and how far each iris may go before too little of it shows,
   the white cuts it or it comes through a lid. What a file may ask for is counted.
4. **One budget for the lids**: what a feeling holds, what follows the eyes and a blink together never shut an eye
   past shut.
5. **Feelings are blended by their squares**, so that two at once do not add up to mush; each has a face and a
   bearing.
6. **Who lies still has one clock**, 22 times a second, for all they do, unless something is just happening to them;
   only the nearest eight do more than blink; breath swells the chest in the bone matrices alone, for hair wakes when
   its anchors move. A turn, an iris and a weight are given out when they move something by a third of a pixel. Posed
   by a tool, dead for a while or switched off: the step ends at once.
7. **A standing foot that the game lets tremble is held**, and what carries the character takes the feet along. A hand
   laid on a wound stays where it was laid, on the bone it lies on.
8. **An error ends the layer**, never the character.

## Consequences

- The active ragdolls' own face writer and EEER's are silent for characters that have a life.
- New facts need Lua only, new motion the natives only. The four native files have to be built together.
- The lean after a hit is EEER's (the same author's), at the strength its author plays with.
- A step takes 2 to 10 microseconds of a worker's time, a pose with it 2 to 3 more on the game's thread. In the game
  one to three characters took 0.026 to 0.036 ms a frame, all on workers. A standing character uploads what it did
  before.
- One who lies still at ease uploads in 15 % of the frames, some 26 MB a second (a reviewer's bench, from near); dead
  or posed nothing.
- A model without eye bones and without look expressions keeps its eyes still; one without expressions has only a
  body.
