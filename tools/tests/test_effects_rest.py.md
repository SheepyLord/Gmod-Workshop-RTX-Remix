# test_effects_rest.py

What the effects leave running while nothing happens: water, glass, fire and smoke, their sounds, the characters' life, joints and holes, and the page
**New effects**. The test reads the shipped Lua for what the game calls every frame, every tick or for every sound (`hook.Add`) and for
endless timers. Whatever a part hangs up it must take down somewhere, or stand in the list `STAYS` with the reason why it may stay.

- A new hook of every frame that nobody takes down fails here, and so does an entry of the list that is no longer true.
- It reads names, not what happens: that a switch really takes everything down is tested by each part for itself (`off` in
  [`hotloader_life_harness.lua`](hotloader_life_harness.lua.md), `switches` in
  [`rtx_water_contacts_harness.lua`](rtx_water_contacts_harness.lua.md) and others), and in the game with bodies flying about.

`python -m unittest tools.tests.test_effects_rest`, or as part of `tools\\test.ps1`. Needs nothing but Python.
