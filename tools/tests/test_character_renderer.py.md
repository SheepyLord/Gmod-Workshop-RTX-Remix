# test_character_renderer.py

Run the native renderer intent fixture and inspect the GMod checkbox, configuration
handling and world submission in [runtime patch 0267](../../runtime/patches/0267-Give-the-GMod-client-the-choice-made-in-the-Remix-me.patch)
and [its camera checks](../../runtime/patches/0268-Confirm-Source-only-on-a-programmable-world-draw-wit.patch).
The unit exercises direct acknowledgement with a depth-disabled overlay, invalid camera
parameters and a valid world submission. The source checks cover the depth target and all
return paths, including frames with no upscaling or active water.

```powershell
python tools/lib/hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_character_renderer.py
```

The [runtime test helper](runtime_patch_unit.py.md) reconstructs the header and its unit test in
`out/tmp` and compiles them with MSVC. Without Windows Build Tools that case is skipped.
The remaining checks read patch text. The simulation on the client runs in
[test_renderer_switch.py](test_renderer_switch.py.md).

Prints unittest results and returns 0 on success. No game, GPU or settings files are needed.
