# fluid_blood_harness.lua

`luajit fluid_blood_harness.lua <repo> <scenario>` runs the add-on's liquid blood beside the companion's real `blood_budget.lua`, `blood_core.lua` and
`blood_impacts.lua`, with small doubles of GMod's functions and a stand-in for the client module that writes down what it is told. Started by
[`test_fluid_blood.py`](test_fluid_blood.py.md). Prints `PASS <scenario>`, exit 0; an assertion that fails ends it with another exit code.

| Scenario | What it holds |
|---|---|
| `fallback` | Source forwards the original data. A missing module, older renderer, disabled liquid, water without a provider, distance or lack of room selects sprites in RTX. |
| `handover` | A hit goes over with its place, direction, strength and seven drops for each sprite; the mist stays; it takes as much of the budgets as the sprites did, and their limits hold; RTX Water answers first |
| `rest` | Nothing hangs on each picture before the first hit and after the last drop; a timer wakes it when what lies begins to dry, and all the time that passed is told |
| `questions` | At most 40 traces a picture, landings included, and no longer than their time; what is asked goes past people and not past water; answers for a free way, a wall and a start in something solid |
| `marks` | A round mark straight down, a drawn-out one aslant, a long one that lies along the flight when it came in flat; one pattern when the player wants no mixture; no turning on the map's models; nothing in the sky, on water or where there is no surface; few marks of small drops; one long mark for a run; the budget of stains |
| `things` | Blood on a prop stays until that moves or goes, and then comes off with its speed; what moves already and bodies keep only the mark |
| `colours` | One rainbow sample reaches the query, liquid, mist, sprite fallback, world and model mark. Variety and droplet switches work independently. |
| `pressure`, `old_module` | Full palette with and without a native liveness mask, high bit, pending hits, delayed landings, aliases, fallback and reuse after release. |
| `samples` | All schemes and biological codes, custom values on both sides of the sRGB breakpoint and a resting palette update. |
| `limits` | Partial native acceptance, failed reservations, old module, no emitter, full particle budget and disabled streams. |
| `receivers` | Thin and moving receivers, opposite or missing normals, re-used entity index and the shared trace ceiling under solid starts. |
| `live_off` | A 45-second stream stops on a changed filter, both families can be retired independently, pending landings stay dry and an old module clears safely. |
| `retry` | A refused palette upload falls back to matching sprites. A frame or new admission retries before the slot is used again. |
| `filters` | Concurrent body exclusions, offset thread origins, a later world hit, stale identities, coincident actors and expiry. |
| `world` | Two engine world marks from one shot, a stale burst before a new shot, frame changes before and after the surface callback, parallel faces, other receivers, current and stale bindings, overlapping shots, independent species filters, external claims, native material compatibility, refused and throwing projections with permanent and rolling budgets, older modules, sprites and cleanup. |
| `clear` | Each off switch, a cleanup, the clear command and the switch to Source take it away at once; an error of the module ends it and says why |
| `stream` | A bleeding that goes on, its end, what does not bleed; a ragdoll does not stop its own blood |
