# test_hotloader_life.py

Life and feelings of Model Hotloader characters (ADR 0531, ADR 0532): runs the scenarios of
[hotloader_life_harness.lua](hotloader_life_harness.lua.md) under LuaJIT, and checks that

- the add-on sends and includes each file in the right realm, after the joints and the active ragdoll, and the render guard knows them;
- no setting is archived and each one has a row on the page;
- the page is reached from the library and the Utilities page, and every phrase is in the seven catalogs;
- a client can only ask, one way in, checked and limited;
- every word the Lua gives the natives is one they know (skipped while their source is not in the tree).

```powershell
python -E -s tools\tests\test_hotloader_life.py
```

Skipped without LuaJIT. Writes nothing.

The faint scenario exercises both temporary and staged loss of consciousness, including the pause between
reactions, recovery, fast interruptions, tools and the final return to rest.

The Use interaction test distinguishes a reversible faint from the last two stages and checks that a visit cannot extend either deadline.
