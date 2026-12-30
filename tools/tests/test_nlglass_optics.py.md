# test_nlglass_optics.py

The tool "Glass & Optics" (`glass/addon/lua/nlglass/optics*.lua`, its entity and its tool) without the game.

```powershell
cd tools; python -m unittest discover -s tests -p test_nlglass_optics.py
```

- Runs [`nlglass_optics_harness.lua`](nlglass_optics_harness.lua.md) in each of its modes: the bodies, their collision, looks and slots, tool with entity,
  server and a player's computer.
- `glass/native/optic_tags.inl` is what [`tags.py`](../glass/tags.py.md) writes, and every slot has a texture hash of its own.
- Lua, the native module and the renderer's header agree on the number of slots and on the flags; the add-on's start file loads and sends each file.

**Needs** LuaJIT, and numpy for the hashes (skipped without). About five seconds. Reads only this repository. **Exit:** unittest's.
