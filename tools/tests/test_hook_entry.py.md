# test_hook_entry.py

Checks the nineteenth native patch to the RTX fixes. [Patch and complete files](../../packages/fixes/licenses/oversized-skinning/hook-entry/README.md)

```powershell
python -m unittest discover -s tools/tests -p test_hook_entry.py -v
```

The tests check the patch's position after `bind-cache`, its recorded source tree and the scanned
function names in the four hook owners. They check the Git blob ID of every complete source and test
file, reverse the patch in a scratch repository, and check each original blob ID or new file's absence.

The standalone test compiles the production header and both signature strings with MSVC x64,
`/std:c++17 /W4 /WX /UNDEBUG`. It checks entry and interior matches, a missing match, a leaf and the
shorter signature's required unwind entry. Set `CL=/Ox /Ob2 /Oi /GL /Gy /GF` to repeat it with the
module's optimisation switches. The compiled test requires the Visual Studio Build Tools and is
reported as skipped when they are unavailable.

Inputs are the tracked patch, source and pin records. Git, the compiler and the test write their
temporary files under `out/tmp` and the tests remove them on exit. The test runs offline.
Exit 0 means all checks passed, and exit 1 reports a failure.
