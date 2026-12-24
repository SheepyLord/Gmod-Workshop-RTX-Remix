# category_manager_harness.lua

Loads the packaged RTX fixes' automatic categorization (`remixlua/cl/remixapi/cl_remix_category_0_manager.lua`)
under stand-ins for GMod, the fixes' map interface (`RTXMap`,
[ADR 0390](../../docs/decisions/0390-the-rtx-fixes-own-map-interface.md)) and the native `RemixMaterial` API, and
checks
[ADR 0213](../../docs/decisions/0213-automatic-categorization-hardened.md):

- a map load's delayed start runs the map scan as a job spread over frames (each frame's step stays small, with a
  clock that costs half a millisecond a look), every write says it is automatic, and brushes, glass, the blended
  displacement (under the tracker's name, not `maps/<map>/..._wvt_patch`), the static prop and the `$decal` overlay
  become decals; the C++ world list has each material once; an unreadable material is counted and skipped; each VMT
  is read once a scan;
- Scan Now again gives the same categories and no second queue entry;
- World Geometry off empties the C++ world list and marks no map geometry while Overlay Decals still marks the
  overlay; with both off nothing is marked; World Geometry on scans again;
- the queue merges a material's requests into one entry, and a frame checks at most 64 entries.
  A 141-material replay checks the order after scattered expirations, a late displacement,
  callbacks that append entries or switch off automatic work and the absence of a full copy
  when no entry expires. A change of settings during a callback must drop expired manual
  entries and keep a new request's index when it reuses an expired automatic name.
  Separate cases exercise a map reset, an error and a nested drain during a callback.
  A surviving manual watch starts or extends its ten seconds before the callback,
  including a switch from automatic categorization to manual alone.
  The harness injects exceptions in the tracker lookups and write. The live request
  must recover without reviving an expired watch. A deliberate refusal remains final.
- a manual `rtx_set_material_category` write is not automatic;
- switching automatic categorization off stops the scan and drops its queued work, keeping manual entries;
- a map change stops the old map's scan and queue, and the old map's delayed start does nothing;
- `rtx_look_hash` on a displacement names the nearest one the line meets, under its tracker name; a later look reads
  only the displacements the line can reach; a line that meets none says so.

Usage: `luajit tools/tests/category_manager_harness.lua <cl_remix_category_0_manager.lua>`. Reads only its argument;
no game, network or file writes. Prints `PASS category manager: ...` and exits 0, nonzero on a failed assertion.
Run by [test_player_categories.py](test_player_categories.py.md).

Add `queue_bench` as the second argument to measure the pending queue in isolation under
LuaJIT. For 256 to 16,384 undrawn materials the native stand-in returns an empty table per
lookup outside the JIT. The script checks all 128 lookups per tick, reports mean milliseconds
over 2,048 ticks and samples Lua heap growth with collection paused over 32 more ticks. It also
reports what the first lap leaves after collection. The figures include the stand-ins.

With the texture tracker's revision (section 12) a queue at rest asks for no material; a changed revision, a request, the
end of a watch and five seconds each start one pass over it. Section 13 lets 1,200 entities be looked at for chrome:
each about once a second, at most 30 in one frame.
