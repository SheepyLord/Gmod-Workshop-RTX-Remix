# relocated_packages.py

Runs `nlctl plan` on inert package data in a generated Steam-library layout. An item directory, its app-4000 parent, the content directory, the Workshop folder, the whole
library and an explicitly allowlisted local archive's parent are tested as ordinary directories,
junctions and directory symlinks. It also checks missing archives and ambiguous Workshop items. Windows error
1314 is reported for a symlink the current token cannot create. Use the same script with a released nlctl to
compare behavior. CTest supplies `--nlctl`, `--gmapack` and `--scratch`. It creates and removes fixtures only
under that scratch directory. A failed assertion or tool exits nonzero.
The Workshop archive leaf is also exercised as a file symlink where Windows permits its creation.
Its configurations set `workshop.account` to `off` (ADR 0313): the test checks the shared-record discovery, and the
production nlctl would otherwise read the signed-in account of the machine that runs it.
