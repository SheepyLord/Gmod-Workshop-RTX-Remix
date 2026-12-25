# 0574. A sound muffler is asked last

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** `nlsounds/lua/autorun/nlsounds.lua` (`S.MufflerLast`), and with it every sound hook of the package: bodies
  and voices, water, glass, the VR weapons. Package only.

## Context

- The game asks the hooks of `EntityEmitSound` one after another in the order of a Lua table, which is chance, until
  one answers. The gamemode's own function is asked after them all.
- **Sound Muffler Extended** (Workshop 3529402381) answers every sound. Whoever comes after it is never asked: beside
  it the game's thuds and a citizen's cries sounded beside ours, and the water missed a grenade.
- Its author names the hook so that it should be asked last. Names order nothing there.

## Decision

1. **At `InitPostEntity`, in both realms, a hook whose name ends in `SMEMuffler` moves into the gamemode's own
   function** of that name. It does there what it did, for every sound that nobody else has answered.
2. **Our own sounds in plain sight of the ear are not handed to it**: it would leave them as they are, and one look of
   ours takes 0.01 to 0.02 ms instead of 0.37 to 0.57. Behind a wall they are, like all others.
3. **`nlsounds_muffler_last`** (1; the server's): at 0 the hook stays where it hangs itself.
4. Its files, settings and switch are never touched, and no other add-on's hook is.

## Consequences

- In the game a fall and a death beside it have our sounds alone; before, the game's thuds and scraping came some
  twenty times beside them.
- Should the add-on hang its hook up again in the middle of a map, it answers first again until the next map. Mufflers
  under other names are not found.
