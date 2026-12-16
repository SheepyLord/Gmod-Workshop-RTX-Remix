# test_runtime_geometry_reuse.py

Checks runtime patch 0139 ([ADR 0401](../../docs/decisions/0401-props-cost-less-cpu-under-rtx.md)): a draw from static
vertex and index buffers whose bytes are unchanged since an earlier draw of the same ranges takes that draw's geometry
hashes and bounding box instead of hashing its geometry again (`rtx.reuseGeometryHashes`, on by default).

- `test_option_declared_and_documented`: the option is declared in `d3d9_rtx.h` and listed in the generated
  `RtxOptions.md`, which the fork's `test_documentation` compares with the runtime's own.
- `test_buffers_count_their_writes`: each D3D9 buffer has an identity from a process-wide counter that starts at 1 and
  a write count that every lock that may write, every unlock and `ProcessVertices` (`SetWrittenByGPU(true)`) advance.
- `test_the_key_names_the_bytes`: the key holds each source's identity, write count, offset, stride and type, the
  index range and type, the counts, the topology, the descriptor, layout and vertex shader hashes and the hash rule,
  with no padding (compared and hashed as bytes); only static buffers no lock holds, read from their current slice,
  without debug data and with the option on, are looked up; each draw starts from no sources.
- `test_hashes_and_bounds_are_reused`: the holds on the buffers move after the lookup, a hit schedules a job that only
  copies the stored hashes or bounds, the hashing and bounds jobs store their result (the hashes after
  `precombine`), and an entry is written once, by the first job that finishes.
- `test_entries_age_out`: every 64 frames entries unused for 600 frames are dropped, all of them when the option is off
  or more than 262,144 are kept; the draw statistics line counts hits, misses and ineligible draws.

From `tools`, run `python -m unittest tests.test_runtime_geometry_reuse`. It reads the patch files only (no compiler)
and runs on every platform. Exit 0 means all checks passed.
