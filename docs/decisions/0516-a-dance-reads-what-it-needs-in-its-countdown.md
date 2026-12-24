# 0516. A dance reads what it needs, in its countdown

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** The Advanced MMD Animation Player's Lua, two places in the Model Hotloader's Lua. Package only.

## Context

- A dance of three and a half minutes is 13 MB of motion and some 12 to 18 MB of built animation, both JSON. Decoded, the
  motion is 70 to 90 MB of Lua tables and the built animation about 70 MB.
- Starting a dance decoded the whole motion, only for its music and its camera path, and kept it until the map changed.
  Starting a build did the same. The built animation was decoded in one frame as well, at the first dance of a session.
- While it runs, a dance writes some hundred bones a tick. For each of them the Model Hotloader looked the dancer's
  carrier up to see whether the bone was an eye, and the client wrote all expression weights as text for the natives in
  each frame.

## Decision

1. **A dance reads its motion's head and tail**, where the music, the camera and the names are.
2. **A build and the first dance of a session decode their file in pieces while the countdown runs.** The countdown is as
   long as before. Whoever needs every frame earlier (a dance that begins, travel options) reads the rest at once. The
   heights of the feet ([0463](0463-dances-keep-the-feet-on-the-ground.md)) are worked out on the frames that are there.
3. **The pieces get a share of the time that passes, not of each tick** (`MMDVMDNPC.WorkSeconds`). After a long frame the
   game makes up for the ticks it missed, all of them in the next one, so a few milliseconds in each tick made that frame
   longer still, and the one after it. A build's motion takes at most a third of the time and 12 ms in one go. A dance's
   file takes as large a share as it needs to be done when the dance begins, between a quarter and two thirds, and 30 ms
   in one go. A piece is 16 KB of text.
4. **The pieces are cut between two lists of numbers.** A file laid out in another way is read in one piece, as before.
5. **In memory a built dance is two lists of numbers a frame**, one for the bones and one for the expressions, each as
   long as it needs to be. The file is the same, byte for byte.
6. **What a load in slices has in hand is in a plain table**, and the functions that work on it are the file's own. LuaJIT
   keeps a function whose call it has compiled, with all that function can reach, until the map ends; one made for each
   load kept 110 MB after every build.
7. **Two whole motions stay in memory at most**, and none longer than half a minute after the last build or debug window
   that needed it. A build that runs or waits keeps its motion, and so does an open debug window, which would otherwise
   pause while it reads the motion again in one piece.
8. **Whether a bone is an eye is read from the carrier bound to the dancer**, two engine calls a bone instead of about
   ten. Only for an eye, and where that carrier may not be the answer, the full question is asked. Expression weights go
   to the natives as the list of numbers it is ([0519](0519-a-characters-vertices-are-made-where-they-are-drawn.md)).

## Consequences

- In a session with two dancers, one of them built there, the server held 67 MB of Lua half a minute later instead of 360
  (`hllua-z1` against the released package in `hllua-s0`). 44 of the 67 MB are the two built dances.
- The client keeps 21 MB for each dance built in the session, its own copy of what it plays, as before.
- **The longest frame of the first dance of a session** fell from 5.8 s to 0.26 s. Both sessions ran on an overloaded
  computer with a second game and too little memory, so this is an order of magnitude and no more.
- **A dancer costs the server 0.10 to 0.15 ms a tick less** and the client some 0.05 to 0.07 ms a frame less (single calls
  timed in the game: 77 instead of 178 microseconds for the step of a dance on one computer).
- 904,620 calls that set a bone, a position, the origin or an expression, over three playback settings, are identical to
  the ones of the old code, and so is the file a build writes.
- A motion with a damaged track is refused when it is built, a moment after the button is pressed instead of at once.
- On a computer that reads forty times more slowly, simulated, the longest frame of a countdown is 50 ms; with a share of
  each tick it was 1,017.
