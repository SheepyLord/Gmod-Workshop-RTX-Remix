# 0702. Explosions and fires are noticed through the client's own tables

- **Status** Proposed 2026-12-30.
- **Scope** `fluid/native` (`net_events`, `net_tables`, `entity_vars`), `fluid/addon/lua/nlfluid/watch.lua`.

## Context

The engine's explosions (`CTEExplosion`) reach no Lua, and Lua cannot read how large a fire is, or how fast a chimney's smoke rises. It has to work on
servers without the package, on the public, dev and x86-64 branches of the game, and must not cost anything where nothing burns.

## Decision

1. **Explosions:** the module puts its function into the client class's own `createEventFn` and hands out an object that passes all 13 functions on. It
   checks before (the class's name and pointer occur once, sections, the table's name, the whole list, the object's functions), puts the old
   function back when Lua lets go, and only hands on for good if somebody hooked after it. Lua is called at once, where the engine calls Lua's own
   effects, so there is no first picture with the flat sprites.
2. **An entity's variables are read by name** from the tables that the client itself uses for what a server sends. Our code has no offsets. Sizes come
   from the client's own functions that write them, five of which are known by their code; any other variable is left out. Nothing is written.
3. **Nothing runs without a fire.** Entities are met by events and looked for once. A timer of one second runs while one could burn, a hook with each
   picture only while there is matter.

## Consequences

- Where a table looks different, `env_fire` counts as an ordinary fire and the rest stays the game's.
- Nothing in the game's files or code is patched.

Rejected: a detour of `PostDataUpdate`, which patches code; asking with each picture; `EntityEmitSound`; a scan of all entities once a second.
