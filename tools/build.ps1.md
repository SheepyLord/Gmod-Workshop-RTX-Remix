# build.ps1

Configures, builds and tests the C++ loader under [`loader/`](../loader/README.md). Enters the
MSVC x64 environment through [`lib/VsDevEnv.psm1`](lib/VsDevEnv.psm1.md), then runs the CMake presets
from [`CMakePresets.json`](../CMakePresets.json) (`win64-debug` or `win64-release`, Ninja generator)
and CTest.

## Usage

```powershell
tools\build.ps1                            # Debug: configure, build, run CTest
tools\build.ps1 -Config Release            # optimised build, PDBs included
tools\build.ps1 -Clean                     # delete out\build\<preset> first
tools\build.ps1 -NoTests                   # skip CTest
tools\build.ps1 -Jobs 12                   # so many compilers at once
tools\build.ps1 -VisibleDesktop            # the tests' windows on the screen
tools\build.ps1 -Config Release -ReleaseTrust   # rehearsal of a v* tag's build: release trust, never bundled
```

CTest runs through [`lib/hidden_desktop.py`](lib/hidden_desktop.py.md) on a desktop that is never shown, and every
test's command is put on it as well: the configure step passes
`-DCMAKE_PROJECT_native_loader_INCLUDE=tools/lib/hidden_desktop_tests.cmake`, kept in the tree's cache, so a
`ctest` started by hand in that tree is hidden too. No test window or console reaches the screen or
takes the keyboard focus ([docs/TESTING.md](../docs/TESTING.md#tests-on-a-hidden-desktop)). `-VisibleDesktop`
sets `NL_TESTS_VISIBLE_DESKTOP=1` for the run, so the launcher runs everything directly, for a person who wants to
watch a window.

## Inputs and outputs

- Reads: the CMake tree (`CMakeLists.txt`, `loader/**`).
- Writes: `out\build\<preset>\` (git-ignored). `-Clean` deletes that one folder. A Release build also builds the package's texture packer
  into `out\build\texpack` ([`texpack\build.ps1`](texpack/build.ps1.md)), a project of its own so that no packaged module depends on it.
- Points `TEMP`/`TMP` at `out\tmp` while it runs, so compiler and test scratch stays inside the
  repo (AGENTS.md rule 9).
- The MSVC environment (`PATH`, `INCLUDE`, `LIB`, `VSCMD_*` and the rest) and `TEMP`/`TMP` hold only
  while the script runs. Every process environment variable is put back as it was when the script
  ends, also after a failure, so the calling shell is unchanged (R1-018).
- Exit: non-zero when configure, build or tests fail (the error names the step).

## Notes

- Static CRT (`/MT`), warnings as errors (`/W4 /WX`), debug info in objects (`/Z7`) and one PDB per
  binary; see the root `CMakeLists.txt`.
- The number of compilers and tests at once comes from [`lib/courtesy.py`](lib/courtesy.py.md) (4 while somebody is at the computer or the
  game runs, 12 otherwise, all on a build server) unless `-Jobs` says it, and everything runs at idle priority there. The test presets'
  six are for a plain `ctest`; the fault-injection tests
  take most of the time ([docs/TESTING.md](../docs/TESTING.md)).
- Never touches a game install. Deploying a build into an install is a separate script (M1).
- [`test.ps1`](test.ps1.md) calls this script right after the convention check.

The optimized Release configuration is also used for development. Only a pushed `v*` tag in the loader workflow supplies release signing trust for a build that is bundled. The script checks the event, ref and `NL_RELEASE_BUILD=1`, and explicitly configures the CMake option on or off at every run.

`-ReleaseTrust` configures the same release trust locally, without setting GitHub's variables: a rehearsal of the tag's build, so its gate can be run before a tag is pushed ([test.ps1](test.ps1.md) `-ReleaseTrust`). It writes `out\build\<preset>\release-trust-rehearsal.txt` before configuring, and [`package_loader.py`](package_loader.py.md) refuses to bundle a release-tier build that carries it: a rehearsal never makes a releasable bundle by itself, the tag's workflow does. The next run without the switch builds the development tier over it and then removes the file. A marked build folder and an unmarked one built with GitHub's four variables are otherwise the same.

 Compilation stops if a release build lacks an enrolled release public key. [ADR 0320](../docs/decisions/0320-signed-project-files.md)
