# check_imports.py

Reads the AMD64 PE import and delay-import directories of each DLL passed to
`python check_imports.py <bootstrap DLL> [...]` using Python's standard library.
CTest `nl_proxy_kernel32_imports` passes the built `winmm.dll` and `wsock32.dll`.
Prints a KERNEL32-only confirmation for each passing file and exits 0 when all pass.
Missing arguments, an import set other than `KERNEL32.dll` alone, a malformed PE or a file error
give a nonzero exit.
Read-only, no network, third-party packages, game launches or filesystem changes. This catches a
new core-library dependency becoming a static bootstrap import during activation integration.
