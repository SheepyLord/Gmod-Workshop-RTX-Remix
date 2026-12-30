# kinds.lua

Client. `RTXFluid.Kinds`: what each of the game's entities gives off. The [table of entities](../../../README.md#entities) says which variables count; the numbers of the game are turned into the
renderer's here.

A kind is `{wants, class, engine, look, follow}`:

- `wants`: the switch it hangs on (`"fire"`, `"smoke"`; none for particle systems, which can be either).
- `class`: the network's name of its class. When the module says that an entity's class is another one, its variables are not believed.
- `engine`: the game draws it with its own code, not as a particle system. It decides which of the game's pictures are left out ([`sprites.lua`](sprites.lua.md)).
- `look(w, vars)`: once a second. Makes, sizes and ends the sources in `w.sources`; `w.room` is how many it may have. `vars` is nil when the variables cannot be read.
- `follow(w)`: twenty times a second. Says where they are. What flies is a line from where it was told last to where it is, so a rocket's trail has no gaps.

`Of(ent)` finds an entity's kind by `GetClass()`: the client names the engine's own classes by their C++ type (`class C_FireSmoke`). `Named(effect)` finds what a particle system of the base game is by its name.
`Keep(w, count)` ends the sources beyond `count`.

Colours of the game become linear and count against a middling grey, which leaves the renderer's smoke as it is made. `hide` is the distance within which the game's own sprites are left out: as far as its
effect of that size reaches.

One's own burning body has no flames while one looks out of its eyes.
