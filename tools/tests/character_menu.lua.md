# character_menu.lua

[test_character_menu.py](test_character_menu.py.md) runs this fixture as
`luajit tools/tests/character_menu.lua <Hotloader Lua module directory> <case>`. The cases load the production
Active menu transport, Life UI and phrase reader. A small Derma recorder, generated actors, a mutable
selection service and a bit-counting network stand in for GMod.

The fixture checks the tree, state eligibility, automatic and explicit passive states, local model edits, late or denied requests, developer
reports, resizing, and host controls. The simulated font tests reserve arrow and scrollbar space.
The activation case covers a stale open menu, a new model, a reused entity index, independent Life controls
and a retained NPC's Wake after the controller is restarted.
The states case checks Wake during rescue, including a sleeping NPC carrier, an already-open menu, the
return of breath and a server that sends only older air fields or no air field at all.
Actual drawing, server simulation and controller motion require an in-game check. Prints the passing
case, exits nonzero on failure and touches no game files, settings or real clipboard.
