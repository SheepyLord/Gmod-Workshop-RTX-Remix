# arc9_camos_harness.lua

Runs the RTX fixes' ARC9 camo patch (`packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/patcher/addons/cl_arc9_camos.lua`,
[ADR 0387](../../docs/decisions/0387-arc9-camos-detail-kept-off-under-rtx.md)) under LuaJIT with a mocked patcher
(`RTXPatcher.RegisterPatch`, `InterceptFunction` with `after`), convars, a stand-in for GMod's `matproxy` module (a
template per proxy, `Init` copying it for a material, `Add` making the materials' proxies anew when a proxy is added
again, `Call` at every bind), materials of Source's fixed-function `VertexLitGeneric_DX7` (their passes fixed when they
are computed, a draw making a detail pass whenever `$detail` is set, `GetTexture` answering the error texture for an
undefined variable, as GMod does), the RTX fixes' detail remover (undefined and computed again once) and ARC9's
`CustomCamo`, `Arc9CustomCamoAdvanced` and `Arc9EnvMapTint` proxies as they behave
(`arc9/client/cl_matproxy.lua`: the camo's texture set at every bind of a part with a camo, a recompute only when it is
taken away).

Usage: `luajit arc9_camos_harness.lua <cl_arc9_camos.lua> <scenario>`; prints `PASS <scenario>` or fails with a Lua
error (exit 1). Scenarios: `bug` (with `rtx_patcher_arc9_camos 0` every draw of a part with a camo makes a detail pass,
whether the material was computed without `$detail` or, after a recompute, with it: the aimed sight's black), `guard`
(`$detail` undefined after every bind, the material computed again once, ARC9's bind run once a bind, its own path when
the camo is taken away, its other variables left alone), `computed-with-camo` (a material computed while the camo was
set is computed again at the first guarded bind), `advanced` (ARC9's advanced camo proxy; one naming no variable left
alone), `templates` (a material loaded after the patch copies the guarded template, nothing wrapped twice), `reload`
(ARC9 adding its proxies again), `switch` (off, on again with one more recompute, `rtx_patcher_arc9 0`), `others`
(`Arc9EnvMapTint` and other add-ons' proxies not wrapped), `error` (ARC9's error goes on with its own message, the
material as ARC9 left it) and `not-ready` (no ARC9: the patch waits, the status command exists). Reads only the patch.
Run by [`test_arc9_camos.py`](test_arc9_camos.py.md).
