# Owned-path tests

The focused test checks that package and enhancement add-on Lua appears in the virtual
`LUA` index while an unrelated add-on file with a different virtual path stays visible.
It checks exact Workshop ownership for the distribution item, a verified enhancement
package and an unrelated item.

Checks that a committed generation's RTX files project into `GAME`, `LUA`, `DATA` and `BASE_PATH` without hiding an unrelated add-on. It also covers owned add-on folders, payload prefixes, path traversal and unknown search paths for the PoC filtered view.
