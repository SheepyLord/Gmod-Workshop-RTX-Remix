# 0461. The radiance cache stays over a camera cut, and its networks are counted

- **Status** Accepted 2026-12-22. Found while the memory of long test games was measured.
- **Scope** Runtime patch 0153. Package only, no loader change.

## Context

- On NVIDIA cards the package lights scenes indirectly with NVIDIA's neural radiance cache
  (`rtx.integrateIndirectMode = 2`). The renderer configured it anew at every camera cut: whenever the view moves more
  than 300 units in one frame, as at a teleport, a respawn, a change of camera in a film or in a dance with camera
  motion.
- Each time 50,659,328 bytes more of video memory stayed taken, most often exactly that. The logs of 2,848 test sessions
  show it for every renderer that writes its memory into the log, the first with patch 0018. A session with 28 cuts
  ended 1.1 to 1.4 GB higher; one with 648 cuts in 86 minutes took 27.7 GB.
- **The library holds the memory back, it does not lose it.** A small program that drives the library without a game
  showed the rule:
  - The library makes a new network whenever its scene bounds, or any other setting but the request to reset, change.
    The renderer moves the bounds to the camera at every cut.
  - It frees the old network only once the new one has lived three frames longer than the old one did. Its count of
    frames starts anew with each network.
  - The oldest network that waits holds up all behind it. After ten minutes on a map, the first cut holds its network
    for ten minutes, and every later cut adds another.
  - The rule foretells 603 of the 668 intervals between two memory lines in the logs that can be checked. The other 65
    have no explanation of their own.
- A first idea was wrong: that the driver gives the memory back once the GPU has nothing left to do. A renderer that
  waited for the GPU at each new configuration kept the memory just the same, in the small program and in the game.
- Nothing in the cache was wrong after a cut. It holds the light at places of the world, not of a picture.

## Decision

1. **A jump of the view alone keeps the cache** (`fork_nrc::keepsCache`), as long as the new place is nearer to the
   centre of the cache's box than the distance at which the box moves with the camera anyway (15,000 units), and the
   scene has not been cleared. A new map, a changed option or resolution, and a place farther away start it anew as
   before. `rtx.neuralRadianceCache.keepOnCameraCut` turns that off.
2. **The library is given a box round the origin that stays.** The box itself moves in the renderer, in the offset of
   the shader constants (`fork_nrc::offsetForBox`): a position is encoded as position times scale plus offset. The
   result is the library's own to two thousandths of a unit. A `static_assert` fails the build if a later library
   encodes positions in another way. So a cache that starts anew can do so without a new network, by the library's
   request to reset.
3. **It takes a new network only while the library holds fewer than two replaced ones** (`fork_nrc::Networks`, which
   counts along with the library's rule; the library's box then takes a step of one unit). A new network is right sooner
   than one that is reset. So at most about 100 MB are held, however many far jumps there are.
4. **A start is helped over its first half second** (`fork_nrc::Start`). The first answers after a start are far too
   bright. After a cut out of the daylight the darkest parts of a room had about six times their settled light with a
   new network, and up to 26 times with one that was reset. Most of what the cache learns from are paths that end in an
   answer of its own, so that light feeds on itself; with a reset network the walls glowed for a second or two. So for
   thirty frames it learns only from paths traced to their end (`proportionUnbiased` = 1), and for the first four it is
   not asked at all. Both are settings of a frame.

**Rejected:**

- Waiting for the GPU at a new configuration: it brings nothing back.
- Destroying the library's context and making it anew: nothing piles up then either, but the first time costs 240 MB
  that stay.
- Keeping the cache at near cuts only: every cut to a far place would still add its 50 MB.
- A reset for every start: no memory at all, but without the help of point 4 in three of six tries a dark room was still
  77 to 303 % too bright a quarter of a second after the cut, against 24 % at most with the published renderer.

## Consequences

- **Memory**, in one test game each on a copy of the public build: forty cuts inside the box, ten to a place 21,000
  units higher and back, and more with pictures. With the published renderer the video memory outside the renderer's own
  allocations went from 979 to 4,022 MB in 60 cuts, one network each. With this one 71 cuts, a new map and six cuts
  there made five networks in all. Between 928 and 1,223 MB were taken, two replaced networks at most were held (101
  MB), and at the end none was.
- **After a cut inside the box** the picture is right sooner than before. With the brightness made equal, the light of a
  dark room was 1.2 % off the settled picture 15 frames after a cut, and 6.8 % with the published renderer; in two
  brighter rooms 0.3 and 0.6 % against 1.0 and 1.1 %. That holds for a place the cache has never seen as well.
- **After a cut to a far place**, out of the daylight into two dark rooms: how far the darkest third of the picture,
  where the light is indirect, is from the settled picture.

  | Frames after the cut | 1 | 6 | 15 | 30 | 60 | 120 |
  |---|---|---|---|---|---|---|
  | darker room, published, two cuts | +468 / +505 % | +35 / +18 | +24 / +15 | +19 / +9 | +15 / +4 | +9 / +3 |
  | darker room, a new network | -43 % | +22 | +17 | +14 | +9 | +3 |
  | darker room, a reset one, two being held | -44 % | +42 | +17 | +14 | +11 | +6 |
  | brighter room, published, two cuts | +51 / +50 % | -7 / -11 | 0 / -4 | +2 / -1 | +2 / 0 | +2 / 0 |
  | brighter room, with this renderer, two cuts | -27 / -27 % | -11 / -4 | -4 / 0 | -1 / +1 | 0 / +2 | 0 / +1 |

  So the first picture is dark where it glowed. With a new network the darker room is right about as soon as before or
  sooner. A cut that finds two networks held is slower there from the 6th frame on, by 2 to 24 points. The tries
  scatter: in three others with a new network the darker room was within 7 % after 6 frames.
- **A limit:** a change of the resolution, or of one of the cache's own options, still makes a new network. The one
  before is held for as long as it had lived, about 50 MB each time.
- The other caches that start anew at a cut (SHaRC, the light cache, the upscalers' history) clear their buffers and
  keep them. They lost nothing and are unchanged.
- `rtx_context.cpp` and `rtx_neural_radiance_cache.*` are NVIDIA's files. After a merge of their `main`, the fork's
  `test_nrc_reset` and the gate test say whether the change is still there. A new version of the library needs the small
  comparison of the offset again.
