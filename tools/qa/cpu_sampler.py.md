# cpu_sampler.py

Measures how much CPU time each selected thread of an existing x64 Windows process used and attributes it to modules and functions. Requires x64 Python 3.10+ and the Windows 10/11 system DLLs. The session driver can prepare the sampler before a scene and collect exactly one measurement window between console markers.

```powershell
python tools/qa/cpu_sampler.py --pid <pid> --main --top 3 --hz 500 --seconds 5 --stack-scan --symbols "<repo>/out/worktrees/rtopt-src/_CompRelease_x64/src/d3d9" --out out/courtyard-cpu.json
```

## Options

| Option | Meaning |
|---|---|
| `PID` or `--pid PID` | Existing target process. The sampler refuses its own PID. |
| `--threads REGEX` | Match the thread description, case-insensitively. Repeat for more names. |
| `--top N` | Select the N busiest accessible threads by user plus kernel CPU time in a 250 ms pre-pass. |
| `--main` | Include the thread that owns the target's top-level `Valve001` window. Without that window, use the oldest accessible thread by creation time. |
| `--hz HZ`, `--seconds S` | Requested sweeps per second (500) and duration (5 seconds on the CLI). Each sweep samples every selected live thread once. |
| `--stack-scan`, `--stack-bytes N` | Enable caller attribution and set the maximum stack bytes per sample (4096 by default, 8 to 1048576). |
| `--chains N` | Keep the first N scanned callers after the leaf, from 0 (off, the default) to 8. A positive depth enables the stack scan. |
| `--chain-rows N` | Maximum rows in the thread's top chains and in each matched function's table. Default 40. |
| `--chain-leaf REGEX` | With a positive chain depth, find functions anywhere in a chain. Repeat for additional case-insensitive expressions, matched against both the function name and `module!function`. |
| `--symbols PATH` | Supply a local PDB or a folder. Repeat for additional files and folders. |
| `--symbols-for MODULE=PDB` | Use this local PDB for the named image, even with a different GUID or age. Give the full image filename, case-insensitively. Repeat for other modules. Every name supplied this way carries `pdb-unverified`. |
| `--group NAME=REGEX` | Add or replace a module group. Repeat in priority order. |
| `--functions N` | Number of rows in each thread's top function and owner tables (20). |
| `--out FILE` | Write the JSON report. The short table is always printed. The parent directory must exist. |

Thread selectors form a union. Omitting all three selects every accessible thread present at preparation. The measured window and the reported sampler CPU both begin after thread selection and the initial module inventory.

## Console markers

With the repository root on the Python import path, a session driver can use its own marker reader.

```python
from tools.qa.cpu_sampler import Sampler

with Sampler(pid, main=True, top=3, hz=500, stack_scan=True, symbols=[pdb_folder]) as sampler:
    wait_for_console_marker(start_marker)
    sampler.start()
    wait_for_console_marker(end_marker)
    sampler.stop()
    report = sampler.report()
```

Construction prepares the target. `start()` returns once the background thread has read its starting counters. `stop()` wakes the sampler for a final sweep, reads the closing counters and joins it. For a timed window, pass `seconds=S` to the constructor and call `wait()` after `start()`. A context manager closes the handles on early exit. Each sampler measures one window. `report()` resolves and caches the results after sampling. The API accepts sequences for `threads`, `groups` and `symbols`, and writes no report file.

The corresponding API arguments are `chains=8`, `chain_rows=40`, `chain_leaf=["DxvkCsThread::synchronize"]` and `symbols_for={"gmcl_rtxfixesbinary_win64.dll": rebuilt_pdb}`. The last argument also accepts the CLI's `MODULE=PDB` strings.

## How to read the CPU account

Each successful sample records the instruction pointer and the increase in `QueryThreadCycleTime` since the previous sample. A zero-cycle interval contributes one observation and zero weight. The instruction at the end of an interval estimates where its cycles went. Sleeping threads can accumulate a few cycles from waking and from sampling. Windows accounts for user and kernel CPU time in coarser ticks.

Every breakdown gives the observation count, cycles, fraction of that thread's cycles (`share`) and CPU milliseconds. Multiply the fraction by the thread's measured user plus kernel milliseconds to obtain `ms`. A thread consuming a whole logical CPU is about 1000 CPU ms/s. `unobserved` retains cycles after the last usable reading or across a failed sample. `unweighted_cpu_ms` preserves measured time if no cycle weight is available.

- `by_module` and `by_group` locate the instruction pointer. `by_owner_module` and `by_owner_group` locate the estimated owner. Each pair of breakdowns accounts for the same thread CPU time.
- `top_functions` ranks the sampled functions. `top_owner_functions` ranks functions in the owning modules. `top_owner_pairs` pairs an owner module with the sampled leaf module and function. For example, a runtime caller of a C library routine contributes to both the runtime caller's row and the runtime/leaf pair. Module base addresses distinguish images that share a filename.
- `no_owner_samples` counts observations for which the owner could not be identified, per thread and overall. The module table also gives the weight of `no-owner`. `failures`, `exited` and successful samples/s are per thread.
- The report gives elapsed seconds, requested and achieved sweeps/s, median and worst microseconds from the suspend request through resume, and the sampling thread's CPU ms and CPU ms/s. These suspension timings include the API round trips. `profiler_process_cpu_ms` includes other threads of an importing driver during that window. Symbol resolution time is outside the window.

## Stack and module attribution

The sampler uses a Toolhelp thread snapshot and `GetThreadDescription`. It opens the process for query and memory read and threads for suspend/resume, context read and query. During a sample it suspends one thread, reads its control and integer context, optionally copies the top of its stack with one memory read, reads the cycle counter and resumes in a `finally` block. Thread handles preserve the final CPU counters after an exit. The sampler needs ordinary access to the target process and changes no files in it.

After resume, the sampler checks 8-byte-aligned stack words in increasing address order. It keeps the first 12 that point into executable PE sections and follow an x64 near call (`E8 rel32` or `FF /2`, including register, displacement and SIB forms). The process's code pages are read on demand and cached. For an infrastructure instruction, the first such caller outside infrastructure owns the sample. Its function is looked up inside the call instruction. Other instructions own themselves. Infrastructure includes `ntdll`, `kernel32`, `kernelbase`, `win32u`, `user32`, `ucrtbase`, `vcruntime140*`, `msvcp140*` and unidentified or non-executable anonymous addresses.

**Owner attribution is a heuristic.** A stale stack slot can contain a genuine return address from an earlier call and name the wrong caller. A short or unreadable stack or an unusual calling sequence can leave the owner unknown. With stack scanning off, infrastructure samples have no owner. `EnumProcessModulesEx` supplies the images and is refreshed for unknown addresses. `VirtualQueryEx` distinguishes executable private memory (`anonymous-exec`, where LuaJIT keeps machine code) from other memory. Other JITs can also use executable private memory.

## Who called a sampled function

```powershell
python tools/qa/cpu_sampler.py --pid <pid> --main --top 10 --seconds 15 --chains 8 --chain-leaf "DxvkCsThread::synchronize" --symbols "<runtime-pdb>" --out out/waits.json
```

Each thread's `top_chains` ranks the sampled instruction followed by its first N scanned callers, nearest stack slot first. Infrastructure functions remain visible, including an OS wait at the leaf. N applies before consecutive repeats of a resolved function collapse. Chain capture reuses the same stack read. The sampler retains the addresses after resume, then resolves and groups them after the window.

Each row has `samples`, `cycles`, `share`, `ms` and a `chain` array of `module!function` symbols with their source. Unresolved entries retain their individual addresses. Shares use all of the thread's measured cycles. A gap without a sample has no chain. With a filter, `chains_through` gives each matching function's totals and its heaviest chains, including chains outside the thread's top rows. A chain contributes once to that function even if it recurses or matches two expressions. A chain can contribute to several different functions' tables. Without a filter the report omits `chains_through`. A depth of zero leaves `top_chains` empty.

**A chain shares the owner heuristic's limits.** Stale return addresses can name old calls. Frames without a frame pointer and JIT code can leave gaps, and the scanner recognizes callers only in executable sections of loaded modules. Stack-slot order does not guarantee consecutive native frames. The symbol source on each entry distinguishes confirmed PDB names, explicitly supplied unverified names, nearest exports and unresolved addresses.

## Default RTX groups

Case-insensitive expressions match either the basename or the full path with forward slashes. The first match wins. A custom group precedes the defaults and replaces any default with its name. For example, `--group "denoiser=^NRD\.dll$"` gives NRD its own row. The defaults follow the module inventory from the Modern House courtyard capture.

| Group | Modules |
|---|---|
| `lua` | `lua_shared.dll` and `anonymous-exec`. |
| `runtime` | `d3d9.dll`, the package's runtime directory, NGX/DLSS and NGX models, NRD, NRC, Streamline, USD and Remix USD plugins, RTX IO, TBB, Aftermath, the runtime's CUDA/NVRTC libraries, NvLowLatencyVk, XeSS and FidelityFX. |
| `gpu-driver` | NVIDIA's remaining user-mode libraries, including `nvoglv64.dll`, `nvgpucomp64.dll`, NVAPI and its DriverStore helpers. |
| `native-addons` | `gmcl_*`, `gmsv_*`, `mmdhl_*`, the game's Lua binary folder and the loader's game-local `winmm.dll`. |
| `game` | GMod/HL2, the engine, client, server, physics, material, studio, filesystem, GUI and other Source modules, plus remaining modules under the game's two binary folders. |
| `os` | Remaining modules under the Windows directory. |
| `other` | Remaining identified or anonymous code. The accounting rows `unobserved` and `no-owner` keep their own names. |

## Symbol evidence

System32 DbgHelp loads each image at its observed base after the window. For each `--symbols` folder the sampler looks for the module's basename with a `.pdb` extension and the PDB basename in the live PE's RSDS record. It also accepts a specifically named file with the same identity. Without a supplied candidate it checks beside the image. Symbol lookup uses local paths and ignores symbol-server environment settings.

The report records the live image's GUID and age, each candidate's identity and, on acceptance, the loaded PDB and the GUID and age confirmed by DbgHelp. Only an exact match receives `source=pdb`. An unreadable or mismatched candidate is reported. A candidate that is not an MSF 7 container with every block it declares counts as unreadable without DbgHelp being asked: Windows Server 2022's DbgHelp faults on such a file. A rejecting or missing PDB leaves the nearest preceding executable export, marked `nearest-export`, or `unresolved` before the first export. A nearest export can be far from the sampled function. DbgHelp undecorates C++ names.

For a rebuild known to contain the shipped code, use `--symbols-for "gmcl_rtxfixesbinary_win64.dll=<rebuilt-pdb>"`. This mapping takes precedence for that filename alone. The sampler loads the chosen PDB directly at the live module's base and confirms DbgHelp's loaded PDB identity against that file. Every name from it carries `pdb-unverified` in function, owner and chain tables, even if the IDs happen to match. The CLI and API emit one warning line per mapped module to stderr when producing the report.

The report records the override path, the live and loaded identities and `layout_check`. For classic MSF 7 PDBs, the sampler reads the linker's final PE section headers from the DBI stream. It compares section names and virtual sizes in order, and compares the sum of raw bytes in code sections against the live PE's `SizeOfCode`. A mismatch or malformed table rejects the override and leaves export fallback. If the section data is unavailable, the warning and JSON say so. **The caller vouches for identical code and function addresses**, including when the layout matches. A requested module absent from the session appears in `unused_symbols_for`.

The CLI prints a thread table and creates or replaces only `--out` when given. Exit 0 indicates a completed report, 1 a target, measurement or I/O error, and 2 invalid CLI syntax. Thread and process exits during a window retain the completed observations. The generated-child tests cover weighting, progress after resume and symbol fallback. [Sampler tests](../tests/test_cpu_sampler.py.md)
