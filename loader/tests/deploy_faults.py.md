# deploy_faults.py

CTest `nl_deploy_faults` (registered in [`CMakeLists.txt`](CMakeLists.txt)). It kills the deployer
for real at every point of six deployment scenarios, and checks that the next run always leaves a
consistent install: exactly as before the deployment, or exactly as after it.

For each scenario it builds the state before the command, then runs the command once without faults
to get the state after it. Then, for every N from 1 until the command finishes, it does this on a
fresh copy of the "before" state:

1. Runs `nl_fault_host <command> <copy> --kill-at N`. The host ends itself with `TerminateProcess`
   (exit 99) just before its Nth file-system change.
2. Runs `nl_fault_host recover <copy>` once, which undoes the interrupted transaction and finishes the
   clean-up.
3. Compares every file's SHA-256, every directory, private hard-link groups and the complete normalized
   journal with both reference states. This includes every file record, owner, package field, generation,
   previous backup, original, directory and rollback hold. Fixture archive locations are relative to the
   known scratch replicas. A fresh timestamp is normalized only after checking its actual on-disk value,
   size and hash. The next counter must equal a reference value and exceed both selected generations.
   A recovered empty first-install journal is equivalent to initial absence. A control removes one
   ownership record and changes just the hold and proves the comparison rejects each. Recovery must
   settle intent, retirement and staging. Replicas preserve hard links within each copy.

Scenarios, on packages built with [`gmapack.py`](../../tools/gmapack/gmapack.py.md) (a runtime with
a payload folder, and a root-files package):

- a first deployment;
- an upgrade: a new runtime folder, and root files replaced, added and removed; the runtime's
  `shared.dll`, the same in every version, is linked into the new folder (ADR 0312);
- the same update with the fault host's `--no-links` flag, extracting after the link fails;
- a rollback of that upgrade;
- an uninstall;
- an upgrade whose runtime payload did not change (a new runtime version, new root files): its
  payload folder is kept (ADR 0312).

The host reports the operation numbers of its hard-link attempts. The test checks that linked and
fallback upgrades actually attempted a link, and that whole-folder reuse needed none. Each scenario
must perform at least five operations, and is killed before every operation that a run without faults makes.

## Another program with a file open

A virus scanner or the search indexer opens new files, for some milliseconds, and shares everything. The loader
deletes files the way Windows always did: the name of a deleted file stays until the last program has closed it, and
its folder cannot go before it. The deployer then leaves the rest to the next run and mostly says so in its report.

- **Three scenarios do this on purpose.** After a kill, the test itself holds a staged file, a staged folder or a file
  of a retired runtime open while `recover` runs. That run must succeed and show that something stays; the next one,
  with the file closed again, must leave exactly the old or the new state.
- **Everywhere else it says nothing about the deployer**, so a trial that met it starts again from a fresh copy, for up
  to 60 s at one change, and prints a line. The host shows it: Windows error 5, 32 or 145 in the report or its notes, a
  deleted name that is still there when the deployer goes on (`still_listed`), or, where the deployer stays silent, a
  result that differs from the right one by folders without a file. A defect of the deployer shows at the same change
  every time: it fails at once, or after those 60 s when it looks like the above. The state a command must reach is
  taken from two runs that agree.

Before 2026-12-21 one such moment failed the test ("recovery left the staging folder", "mixed state").

```powershell
python -I -B loader\tests\deploy_faults.py --host out\build\win64-debug\loader\tests\nl_fault_host.exe `
  --gmapack tools\gmapack\gmapack.py --scratch out\tmp\deploy_faults
```

## Inputs, outputs, exit

- `--host`: the `nl_fault_host.exe` build. `--gmapack`: `tools/gmapack/gmapack.py`. `--scratch`: a
  folder it may delete and recreate (CTest passes one in the build tree).
- Writes only below `--scratch`, and removes it on success.
- Exit 0 when every interruption ends in the old or the new state; otherwise it exits with a message
  naming the scenario and the change number.
- Takes one to two minutes with a Release host (some 410 kills), longer beside other builds. The
  in-process tests in `test_deploy.cpp` add interrupted recoveries and a failure at every change.
