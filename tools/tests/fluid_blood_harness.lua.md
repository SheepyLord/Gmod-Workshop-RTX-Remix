# fluid_blood_harness.lua

`luajit fluid_blood_harness.lua <repo> <scenario>` runs the add-on's liquid blood beside the companion's real `blood_budget.lua`, `blood_core.lua` and
`blood_impacts.lua`, with small doubles of GMod's functions and a stand-in for the client module that writes down what it is told. Started by
[`test_fluid_blood.py`](test_fluid_blood.py.md). Prints `PASS <scenario>`, exit 0; an assertion that fails ends it with another exit code.

| Scenario | What it holds |
|---|---|
| `fallback` | Without the module, with an older renderer (asked again after ten seconds at the earliest), with `rtx_fluid_blood` 0, while Source draws, under water, from far away and without room the sprites of before are drawn, all of them |
| `handover` | A hit goes over with its place, direction, strength and seven drops for each sprite; the mist stays; it takes as much of the budgets as the sprites did, and their limits hold; RTX Water answers first |
| `rest` | Nothing hangs on each picture before the first hit and after the last drop; a timer wakes it when what lies begins to dry, and all the time that passed is told |
| `questions` | At most 40 traces a picture, landings included, and no longer than their time; what is asked goes past people and not past water; answers for a free way, a wall and a start in something solid |
| `marks` | A round mark straight down, a drawn-out one aslant, a long one that lies along the flight when it came in flat; one pattern when the player wants no mixture; no turning on the map's models; nothing in the sky, on water or where there is no surface; few marks of small drops; one long mark for a run; the budget of stains |
| `things` | Blood on a prop stays until that moves or goes, and then comes off with its speed; what moves already and bodies keep only the mark |
| `colours` | Linear light, one number for each colour, a new scheme reaches what is in the air, four colours in a hit of the rainbow with marks of the same pattern, never more than 32 numbers |
| `clear` | Each off switch, a cleanup, the clear command and the switch to Source take it away at once; an error of the module ends it and says why |
| `stream` | A bleeding that goes on, its end, what does not bleed; a ragdoll does not stop its own blood |
