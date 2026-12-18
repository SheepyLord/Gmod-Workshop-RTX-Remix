# windows_imports.py

Names the native files Windows 10 cannot load: `.dll` and `.exe` files that import a function only Windows 11 has
([ADR 0423](../docs/decisions/0423-the-runtime-ships-rtx-io-7-so-windows-10-can-load-it.md)). Windows refuses a file
whose static import its system DLL does not export (error 127), and every module that links it: RTX IO 0.6.39557084's
`rtxio.dll` imports Windows 11's I/O ring functions, the runtime's `d3d9.dll` links it, and on Windows 10 every RTX
start fell back to one without RTX.

It reads the PE import tables itself (static and delay-load, 32- and 64-bit, through a read-only memory map, so a
300 MB `d3d9.dll` takes a fraction of a second) and needs no package. The functions it knows are the ones Microsoft
documents with "Minimum supported client: Windows Build 22000" that Windows 10 does not export: the I/O ring API
(`CreateIoRing`, `SubmitIoRing`, ... and ntdll's `Nt*IoRing` calls, or any `api-ms-win-*ioring*` API set), the CPU set
mask functions and `GetMachineTypeAttributes`. Extend `WINDOWS11_ONLY` from Microsoft's documentation only.

[`package_workshop.py`](package_workshop.py.md) runs it over every combined package: a static import stops the build,
a delay-loaded one (which fails only when called) is a warning.

## Usage

```powershell
python tools\windows_imports.py <file or folder> [...]          # one line per file with Windows 11-only imports
python tools\windows_imports.py out\inputs\runtime --json        # the findings as JSON
```

Files that are not readable PE images (and anything not ending in `.dll` or `.exe` in a folder) are skipped.

As a module: `imports(data)` lists `(dll, function, "static"|"delay")` for a PE image given as bytes;
`windows11_only(imports)` keeps the Windows 11-only ones; `check_file(path)`, `scan(paths)` and `describe(findings)`
work on files.

## Exit codes

- 0: no file has a static import of a Windows 11-only function (delay-loaded ones are printed).
- 1: at least one has.
- 2: a path does not exist.

Read-only; writes nothing.
