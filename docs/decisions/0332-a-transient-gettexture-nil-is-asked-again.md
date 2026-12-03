# 0332. A transient GetTexture nil is asked again

- **Status** Accepted 2026-12-03: the user's report after ADR 0331 was published, with the errors pasted: opening the
  spawn menu still raised `lua/derma/derma_gwen.lua:14` (and `:66`, `:95`) "attempt to index local 'tex' (a nil
  value)" from the menu bar, scroll bars, a check box, a number box and a category header. A fix of the reported
  error, so no choice of the user's was needed.
- **Scope** The RTX fixes' Lua in the package: `remixbinary/lua/autorun/cl_rtx.lua`, client realm, once the fixes'
  client module has opened. No native module, loader or runtime change.

## Context

ADR 0331 took the fixes' texture tracker's material variable lookups off the engine's shared name search on the render
thread: the menu skin's texture read nil twice in 88,106 frames instead of 44 in 24,095. A remainder stayed, mostly in
a map's first seconds, and needs the fixes' module (none in seven runs with it refused); its source was not found
([branch-gates-report.md](../handover/branch-gates-report.md#the-fix-in-the-native-module)).

The user's game had the patched module (the loader's status: the package of ADR 0331; the module on disk its build)
and had moved to a new public build, 27124575, at 13:29 that day. Their errors came in one burst while the spawn menu
opened, beside a remaster's `[Light2RTX] Cleared all RTX lights`, which their map packs print at a map's start and 20,
40 and 60 s after it. Each error is a separate skin part, as a single missed read gives; the spawn menu paints
hundreds of skin parts a frame, so a rare miss in a map's first minute turns into a burst there.

Not reproduced elsewhere: a copy of build 27124575 with the package, the spawn menu and the context menu opened three
times (no error, two nil reads while the map loaded); the same with 790 of the user's 823 Workshop add-ons mounted (no
error, three while loading); the Model Hotloader's library with a character's preview drawn (no miss); the user's own
game on gm_construct with its remaster (no miss, no error). Read raw on build 27124575, eight materials each frame still
missed 2-7 times in 36,000 reads per run.

## Decision

- Once the fixes' module has opened, `cl_rtx.lua` wraps `IMaterial:GetTexture` (the client realm's metatable): a nil
  answer is asked again, at most twice. A material that has no such texture answers nil after three calls; any other
  answer is the first call's. The engine's function stays as `NativeLoaderGetTexture` on the metatable, which also keeps
  a second load from wrapping twice.
- A LuaJIT test runs the block alone against a stand-in material that misses a set number of calls.

## Consequences

- Measured on the copy of build 27124575, three runs of eight materials read each frame for 4,500 frames with the
  spawn menu opened twice: raw reads missed 7, 3 and 2 times, reads through the wrapper none; no Lua error.
- Every Lua reader of a texture is covered, the Derma skin's and any add-on's, whatever thread's search caused the
  miss. A missed read costs up to two more calls; a hit costs nothing more.
- The race itself stays where ADR 0331 left it; a native reader (Source's own C++ code) can still meet it.

## Alternatives

- **Guard the Derma skin only** (a skin whose texture reads nil skips the paint): the other readers stay exposed.
- **Find the remainder's source first**: not found by switching the fixes' parts off one at a time
  (branch-gates-report.md); the user's errors needed a fix now.
