# character_loads.lua

Use [test_character_loads.py](test_character_loads.py.md) or run this fixture on the hidden desktop.

```powershell
python tools/lib/hidden_desktop.py -- luajit tools/tests/character_loads.lua fixture packages/model-hotloader/mmd_hotloader/lua/mmdhl tools/tests/hotloader_active_harness.lua
```

The first argument selects the active harness's shared game fixture. The other arguments locate the add-on and harness.
The synthetic carrier uses anatomically aligned bone frames and covers the visible body of a hidden NPC. Static, stacked, measured, frozen, thawed and supported loads exercise
the real sampler. Contact, awareness, reach, hand ownership, a third participant and changing bindings exercise plain and
active arm requests. Reversed and dense contact reports exercise priority, the three-point limit,
a transient loss of support, a changed actor binding, the single retry and idle cost. Output is one PASS marker per group and exit 0 on success. A Lua error exits nonzero. No game, disk
or network writes.

The fixture retires a physics object between two reports and checks a pin with a missing opposing face.

Additional cases retire a prop before the next simulation tick and a support before the next arm update.
The capacity cases replace a full set of light props, preserve sleeping supports and smoothing across
different report orders, exercise genuine overflow, retain a frozen wrist when one or all props
are fixed and recheck a standing player before recovery.
The sleeping-bone cases put a prop on a frozen forearm of an awake body, a plank across an awake and a
frozen bone and a crate on a sleeping body, also one that slept before the first look, and a load of two
sleeping parts. Two bodies at rest against each other start no gesture, and sleeping neighbours are not
read.
Each contact point names its body by a handle of its own, equal to the others but no table key, as in the game.
The point cases rest a free, frozen and welded prop and a vehicle on one to eight points, a plank across two
bones, a plate with a measured load and a player who steps on and off it, and two parts of another body. Each
of these bodies counts its own mass once.
The weld cases tie and cut a prop that lies still and count the lookups over four seconds.
A pair that touches while one of them is held starts no quiet interval and can brace once let go.
