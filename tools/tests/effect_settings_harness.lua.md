# effect_settings_harness.lua

LuaJIT harness for [`test_effect_settings.py`](test_effect_settings.py.md): finds every setting of the package's effects and every
control a player has for them. The shipped pages build themselves on a form that remembers: RTX Water, Glass settings, Life and
Feelings, the ragdoll joints, the experimental fingers, bullet holes, the active ragdoll and New effects. Each control is touched as
a hand would (a box ticked, a slider dragged to both ends, every choice taken), and it is written down which setting moved, whether
by its name, by a console command or by what the glass page sends to the server. Then everything is changed and the page's reset
button is pressed.

`luajit effect_settings_harness.lua <repository root>` prints lines of fields between tabs and `done`:

- `setting <part> <name> <default> <least> <most>`
- `control <page> <kind> <setting> <text> <least> <most>`; a text says which catalog it is from (`water:`, `glass:`, `fluid:`, `companion:`,
  `characters:` with its key)
- `reset <page> <button>` and, for what that button did not put back, `kept <page> <setting> <value>`

The settings of water, New effects and the glass's server half are those the files create while they load; the rest of the glass and
the character library's tables are read out of the files, because these want the whole game. Reads only the repository.
