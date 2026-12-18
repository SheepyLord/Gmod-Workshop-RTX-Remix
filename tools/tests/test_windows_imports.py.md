# test_windows_imports.py

Tests for [`windows_imports.py`](../windows_imports.py.md) and the package's refusal of native files Windows 10
cannot load ([ADR 0423](../../docs/decisions/0423-the-runtime-ships-rtx-io-7-so-windows-10-can-load-it.md)).

The PE images are made by the test (`make_pe`): one section holding static and delay-load import tables, 32- or
64-bit. The tests check that:

- a static import of `kernel32.dll!CreateIoRing` is found, beside ordinary imports, and a delay-loaded one is reported
  as such;
- Windows 10 functions, other DLLs' functions of the same name and the import of other libraries pass; the I/O ring
  API set is caught, also in a 32-bit image;
- files that are not PE images (the package tests' `b'MZ runtime'`, text, an empty or cut file) are skipped;
- the command line exits 0 for clean files and delay-loads, 1 for a static import, 2 for a missing path, and scans
  folders by `.dll` and `.exe` only;
- `package_workshop.combine` refuses a part whose `rtxio.dll` has a static Windows 11-only import, writing no archive,
  and reports a delay-loaded one as a warning;
- the runtime part's stored `rtxio.dll` (decompressed from `packages/runtime`) has no Windows 11-only import; skipped
  when Git LFS content was not fetched.

```powershell
cd tools; python -m unittest discover -s tests -p test_windows_imports.py
```

Writes only under `out\tmp` (removed afterwards). Exit code: unittest's.
