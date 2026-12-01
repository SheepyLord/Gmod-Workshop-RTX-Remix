# test_bind_pins.py

Checks the twentieth native patch to the RTX fixes, `bind-pins`: the bind cache pins scene materials only, never the
menu's, the HUD's or web panels' generated materials (the code validation of 2026-12-01, findings F1 and F3).
[Patch and complete files](../../packages/fixes/licenses/oversized-skinning/bind-pins/README.md)

```powershell
python -m unittest discover -s tools/tests -p test_bind_pins.py -v
```

The tests check the patch's position after `hook-entry`, the recorded source trees before and after it, and that the
README carries the built module's record. They check the Git blob ID of every complete source and test file, reverse
the patch in a scratch repository and check each original blob ID or new file's absence; the tracker before the patch
is the `bind-cache` copy, which `hook-entry` left unchanged. They read the tracker: `ReadMaterial` decides the pin
from the VGUI texture group and `MaterialFilter::IsNonSceneMaterialName` and reads an unpinned material from the
thread's `TextFacts` before the pinned table; `SetCurrentMaterial` checks an unpinned material's `$basetexture2`
without a texture pin; a new epoch clears the thread's table; the identity check's debug line ends in a newline.

The standalone test compiles `bind_pins_test.cpp` against the patch's `bind_decision_cache.h` with MSVC x64,
`/std:c++17 /W4 /WX /UNDEBUG`: the pin rule, an object deleted and recycled with its name buffer reused for other
text, the flag in the key, a null name, 64 objects in four slots with no reference ever taken, and `Clear`. Set
`CL=/Ox /Ob2 /Oi /GL /Gy /GF` to repeat it with the module's optimisation switches. The compiled test requires the
Visual Studio Build Tools and is reported as skipped when they are unavailable.

Inputs are the tracked patch, sources and pin records. Git, the compiler and the test write their temporary files
under `out/tmp` and the tests remove them on exit. The test runs offline. Exit 0 means all checks passed, and exit 1
reports a failure.
