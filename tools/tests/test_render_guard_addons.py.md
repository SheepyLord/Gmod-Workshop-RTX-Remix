# test_render_guard_addons.py

The Workshop character identity module only reads package and cache metadata. This check requires
its virtual path to stay outside the render guard's bundled material exemptions.

The Enhanced sky controller and its weather data use the ordinary rendering policy. The bundled-path
test includes both among the companion modules that need no material or render-target exemption.

VR-V1-E: the VR page is explicitly an ordinary companion path in the inventory assertion. It gains no render
guard exemption; the wrist canvas is checked independently against the production guard by the VR harness.

R20-C preserves the exact legacy exemption inventory but explicitly keeps the new screen/blood
parts and eight new companion modules out of it. They use ordinary particle/decal/material paths for
R20-D's general compatibility work. The inventory test rejects either stale legacy exemptions or
an accidental new exemption for these files; packaging a part does not grant rendering-policy trust.

Runs twenty-four R8-C LuaJIT scenarios through the production guard using
[render_guard_harness.lua](render_guard_harness.lua.md) and the authored
[add-on call replays](render_guard_addon_replays.lua.md). Run from the repo root:

    python -m unittest discover -s tools/tests -p 'test_render_guard*.py' -v

The normal tools/test.ps1 discovers these tests. LuaJIT is required to execute them; unittest
reports a skip if it is absent. Each scenario runs in a separate process with a 20-second timeout.
Only repository code/fixtures are read; no third-party Lua, native game, GPU or config is used.
Inputs are the actual companion guard and harness paths. One additional static test checks exact
bundled path exemptions against package file indexes/SHA-256 values and the companion/glass/fluid Lua,
with no internal collisions or extra trusted names. The Lua cases replay all 354 exemptions and
both PBR readers/hotloader, untrusted shader draws/reuse, label collisions, material mutations,
1,200-path/image/trusted/repeat cost bounds. No wall-time threshold is asserted. No persistent side effects. A failed
assertion/process makes unittest exit nonzero; zero means success. The combined guard suite has
47 unittest methods and 49 LuaJIT scenario invocations, including the existing containment regressions
and one static test. [bench_render_guard.py](bench_render_guard.py.md) separately records timing.

V2/F classifies the dormant server nativeloader_vr_server.lua alongside the VR page as ordinary policy. The server stub calls no rendering API and adds no production guard exemption. This is the one required test-inventory maintenance outside the task F path list.

The compatibility include uses the ordinary Lua policy and requires no rendering exemption.

The [renderer switch](../../docs/decisions/0597-in-game-renderer-switch.md) only requests
a mode and restores settings. Its exact client path belongs to the ordinary group. This
test rejects direct material or render-target creation there and still compares the entire
remaining inventory against the production guard.

The Animation Player's local timing helper uses only the normal policy. Require
its indexed path outside the exemption list and fail if it requests materials
or render targets.

Both the client renderer controller and the home page are ordinary Lua paths. The check rejects a new material exemption for either.
