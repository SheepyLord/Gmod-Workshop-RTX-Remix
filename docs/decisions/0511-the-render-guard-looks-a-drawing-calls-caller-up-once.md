# 0511. The render guard looks a drawing call's caller up once

- **Status** Accepted 2026-12-22 (found while the drawing of a menu was measured, 2026-12-21).
- **Scope** Package only: the companion's render guard,
  [`_nativeloader_guard.lua`](../../companion/nativeloader/lua/autorun/_nativeloader_guard.lua.md), in RTX starts. No native
  module, loader or runtime change. What it refuses and what it lets through stays the same.
- **Keeps** the rules of [ADR 0086](0086-inert-shader-effects-and-safe-guard-fallbacks.md) and
  [ADR 0279](0279-omit-unsupported-draws-and-protect-the-rtx-sky.md), and makes asking for them cheaper.

## Context

- In an RTX start the guard stands before `surface.SetMaterial`, the textured `surface` rectangles, the `render` material
  bindings, the screen quads and the state changes. At each of them it asks two things about the code that calls: does its
  file belong to one of the screen-space effect add-ons whose draws are inert, and does the package ship it.
- To answer, it named the caller's file and line every time: a look into the call stack with the line, and several string
  operations on the path. A rectangle with a binding of its own cost two such looks.
- These are the calls that every menu and every HUD is made of. GMod's own skin draws each framed element with one binding
  and nine textured rectangles (`GWEN.CreateTextureBorder` in `lua/derma/derma_gwen.lua`). A window with a hundred of them
  makes a thousand calls in every frame, and HUD add-ons add theirs.

## Decision

1. **The answers are remembered for the calling function.** Both belong to its file, and a function never changes its file.
   `policy.caller` keeps them in a table with weak keys, so that nothing is kept alive by it.
2. **For functions that are made anew in every frame, they are remembered for the file**, by its name. After 2,048 files
   the table starts again.
3. **Only a refusal names the file and the line**, as the console and the diagnostics show them.
4. **What the answers are made from does not change while the game runs**: the list of effect files and the list of the
   package's files are fixed when the guard starts. So a remembered answer is the answer it would give.

## Alternatives

- **To ask once for a hook's callback** and trust everything drawn below it. A callback calls functions of other files, and
  the question is about the one that draws. Effects would get through, or whole HUDs would be refused.
- **To ask at the binding only, and not at the rectangles.** An effect's file may draw with a material that somebody else has
  bound.
- **To let GMod's own files through without a look.** To know that a file is GMod's takes the same look.

## Consequences

- The guard's own share of a frame with 1,000 such calls, measured offline
  ([`bench_render_guard.py --workload drawing`](../../tools/tests/bench_render_guard.py.md)): the median of 500 frames, and of
  five runs of it, under LuaJIT 2.1 on a computer that had other work to do. The drawing itself is not in it, and no game
  was timed.

  | 1,000 calls a frame | Before | After |
  |---|---|---|
  | A menu: 100 framed elements of GMod's skin | 1.40 ms | 0.33 ms |
  | HUDs: 20 add-ons with 25 icons each | 1.91 ms | 0.45 ms |
  | 500 painters that an add-on makes anew in every frame | 1.85 ms | 0.76 ms |

- It is time of the game's main thread. Where the graphics card sets the pace, as it often does with RTX, the number of
  frames stays what it was.
- The scenario `hot_paths` of [the guard's tests](../../tools/tests/test_render_guard.py.md) counts what the guard asks about
  its callers. It fails with the guard as it was.
