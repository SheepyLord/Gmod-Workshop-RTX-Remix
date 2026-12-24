# cl_rtx_misc.lua

Owns client proxy creation/removal and the generic model draw fixer. The fixer leaves procedural
shards, the player proxy and entities marked RTXCustomDraw alone, preserving their material
and bone rendering. Ordinary entities retain the existing lighting/submaterial fixes. The fixer runs
for every draw of every entity, so it asks the metatables directly, keeps each entity's changed
sub-materials for up to half a second and makes no garbage. Proxy
switches are archived client convars; this script never writes Remix user.conf. Source sidecar
excluded from deployed Lua scripts by package_fixes.py. Tests:
`tools/tests/test_entity_draw.py`.
