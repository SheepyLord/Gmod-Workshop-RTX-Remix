# watch.lua

Client. `RTXFluid.Watch`: which of the game's entities burn or smoke, and the only hook and timer that all of this has.

- **They are met** when they come into being (`OnEntityCreated`, `NetworkEntityCreated`) and looked for once at the start of it all. Never again in between: nobody walks through all entities a second time.
- **`RTXFluid.Look`**, a timer of one second, runs while there is at least one that could burn or smoke. It asks for each one's variables and lets its [kind](kinds.lua.md) make, size and end its sources. Those that are dormant, farther than
  6,000 units or switched off have none. The nearest come first: 80 sources in all, at most six for one thing, fewer for each when many burn. A new source is told at once.
- **Over several pictures:** at most eight entities are asked in one, the nearest first (`RTXFluid.LookOn`, a timer that is there only while some of a look are left).
- **Let go:** an `info_particle_system` whose effect is nothing of ours is dropped as soon as its name is known. A map can have hundreds of them.
- **`RTXFluid.Follow`**, a `PostRender` hook (single-player's menu stops `Think`, and the renderer forgets a source that it has not heard of for two seconds), runs while there is a source, or matter that is left of one or of a blast. Twenty times a second it lets the kinds say where their sources are and has [`bodies.lua`](bodies.lua.md) tell who moves near them. 1.5
  seconds after the last source and blast it asks the renderer twice a second whether anything is left, and takes itself down when nothing is.
- **The smoke keeps the game's time**: ten times a second the hook compares `CurTime` with `RealTime` and tells the renderer when the game goes slower, faster or stands still, once more when it goes as usual again.
- An entity's end ends its sources: `EntityRemoved`, hung up only while something is watched, and `IsValid` for those that go without a word.

`Start()`, `Stop()`, `Scan()`, `Add(ent)`, `Drop(ent)`, `Look()` (now), `Wake()` (a blast needs the hook). `test_effects_rest.py` holds that nothing stays; the scenario `rest` of the harness, too.
