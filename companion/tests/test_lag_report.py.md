# test_lag_report.py

Runs the six scenarios of [`lag_report_harness.lua`](lag_report_harness.lua.md) (client, server, ulib, ulib_guard,
copy, failure) against the companion's `nativeloader_lag_report.lua` (R28; `ulib_guard`, ULib's records holding the
render guard's wrappers, from ADR 0257).

Usage from the repository root: `python -I -m unittest discover -s companion/tests -p test_lag_report.py`. Needs
LuaJIT (found as in `test_mmd_alpha.py`); skipped when it is not installed. Each run has a thirty-second timeout.
Changes no files, game or network. unittest exits zero on success, nonzero on a failure; the repository's companion
checks discover it with the other tests there.

The scenarios include `guard_sky`: sky hooks and the gamemode's sky methods in the render guard's wrappers, named after
their add-on and put back without the guard's second layer (the code validation of 2026-12-01, C1, C2).
