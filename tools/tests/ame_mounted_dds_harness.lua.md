# ame_mounted_dds_harness.lua

Loads `cl_28_rtx_enhance.lua` under LuaJIT with in-memory DDS files, a loose-file stand-in
and a range reader. Checks first access, a legacy file shorter than the DX10 probe, profile
seeding, thumbnail decoding, equal-size replacement, paced multi-chunk reads, invalid replies,
unsafe paths and loose-file precedence. It never loads a game, touches user settings or writes files.

Run through [the Python test](test_ame_mounted_dds.py.md) or pass the editor Lua file as the
first argument. It prints `PASS mounted DDS` on success and exits nonzero on an assertion or error.

An optional second argument supplies the missing-file size. The default is zero, as observed with `BASE_PATH`. An empty loose file still takes priority. The mounted case checks the archive size and digest before decoding.
