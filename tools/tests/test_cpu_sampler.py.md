# test_cpu_sampler.py

Exercises the CPU sampler on x64 Windows. The fixture is a child of the test interpreter with four threads named through `SetThreadDescription`. One feeds the same 64 MiB buffer to a single OpenSSL SHA3-512 context, one increments a counter in Python, one sleeps between increments and the control thread answers counter requests over a pipe.

The library worker reuses its buffer and context so most sample weight falls on native library code. With the previous PBKDF2 workload, Windows heap routines in `ntdll.dll` could legitimately lead the leaf table while OpenSSL led the owner table. Each large update releases Python's interpreter lock so both busy workers can progress.

```powershell
python tools/tests/test_cpu_sampler.py -v
```

The marker-window test samples all four threads for 1.8 seconds. It checks cycle weighting, user/kernel CPU accounting, own and owner modules, function metadata, raw sample counts, group overrides and progress on every thread after the window. The library must lead its worker's leaf table and the Python runtime must lead the counter worker's. The test process, its child and the CLI case's sampler run at high priority to reduce interference from other programs.

Other cases cover name/top/main selection, the oldest-thread fallback, an individual thread exiting, the entire target exiting, and resume after an exception inside the suspended section. The child allocates empty private pages with different protections and maps a system image after the initial inventory to check address classification and module refresh. The suite also checks call encodings, the RTX module groups, an invalid PID, the sampler's PID and a CLI report with an unreadable PDB.

The chain test has a child thread repeatedly parse a long hexadecimal string through ctypes. It checks the order of `PyLong_FromString`, `PyLong_FromUnicodeObject` and the calling FFI module, and finds the functions through repeatable filters. Synthetic cycle counts check grouping after symbol resolution, repeat collapse, recursive matches, infrastructure leaves, whole-thread shares and filtering before the row limit.

A generated MSF directory tests a section stream index split across two discontiguous pages, section names, virtual sizes, code size and a missing layout. On an interpreter with its matching PDB installed, the suite changes the identity of a temporary copy of that PDB. Ordinary symbol lookup must reject it. A named override must resolve the known child workload with `pdb-unverified` across the report and reject the same file for a different image. This integration case skips when the interpreter's optional PDB is absent.

The suite skips the sampler tests off x64 Windows. It needs Python's standard library. The CLI case creates its inputs and output in a temporary directory under `out/tmp`. Every target is the test's own child. Exit 0 means the tests passed or were skipped. A failure returns a nonzero status. [Sampler usage](../qa/cpu_sampler.py.md)
