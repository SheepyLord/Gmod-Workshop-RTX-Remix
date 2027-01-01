# test_rtx_water_contacts.py

What a body does in RTX Water's water, tested without the game: [`rtx_water_contacts_harness.lua`](rtx_water_contacts_harness.lua.md)
runs the shipped Lua with bodies made of boxes that fall, float, are dragged and lifted out of a lake at z = 0. One test for
each of its scenarios (`views` and `source_...` while Source draws), and one that every Lua file of the add-on is loaded and sent
to clients. The `admission` fixture covers hit notifications and fallback when the listener has no free channel.
The `palette` fixture exercises native and fallback water choices and checks what the client actually sends.

```powershell
python -m unittest discover -s tools/tests -p "test_rtx_water_contacts.py"
```

Needs LuaJIT (`luajit` on the path, or under `%LOCALAPPDATA%\Programs\LuaJIT\bin`); the scenarios are skipped without it.
Reads only. Exit code 0 when all pass.
