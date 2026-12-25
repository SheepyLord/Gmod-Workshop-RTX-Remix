# glass_look_harness.lua

Checks [`shape.lua`](../../glass/addon/lua/nlglass/shape.lua.md) under plain LuaJIT on real fractures (120 panes, one to seven
hits each by bullets or bodies): what stands is drawn whole (the faces' area is the cells'), every triangle is finite, has
unit normals and runs clockwise seen from outside, each crack hangs together with a hit or a hole, a shard is about as large
as its piece, neighbours share the bent line between them, nothing moves on the frame, and ribbons and stars keep to their
places in the picture.

```powershell
luajit tools/tests/glass_look_harness.lua glass/addon/lua
```

Prints counts; exit 0, nonzero on a failed assertion. No files, no network. Run by [`test_glass_look.py`](test_glass_look.py.md).
