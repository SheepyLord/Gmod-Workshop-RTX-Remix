# nlglass.lua

The bootstrap, and nine presets for the spawn menu: three kinds in three sizes.

Loaded by GMod autorun in each realm. Includes shared, server or client modules in order, serves client files and registers inherited pane presets. Serves G1-B debris*.lua and world*.lua files when present, including supporting modules for remote clients; the client includes debris.lua, which owns its own includes. Both tasks must be assembled before shipping. No direct file writes.

This is a runtime Lua module, not a process: it has no exit code. Engine/load errors propagate to the caller. See the glass README for the full setting and frame contract.

R7-C also includes shared `debris_bullets.lua` before server/client setup. Its post-bullet observer
is server-only; clients only receive clipped rays. The existing debris-file rule serves all new
scene/expiry/bullet helpers to remote clients.

R8-G also includes debris_melee.lua after the shared hit router; its observers run only on the server.

It also loads the tool "Glass & Optics" (`optics_shapes.lua`, `optics.lua`; then `optics_server.lua`, or `caustics.lua`, `optics_client.lua` and `optics_panel.lua`) and
registers a class for each of its shapes (`nlglass_optic_prism` and so on), based on `entities/nlglass_optic`.

Without RTX ([ADR 0395](../../../../docs/decisions/0395-without-rtx-the-whole-package-stands-down.md)): its first line returns in a start where this machine's loader did not start RTX
(`NativeLoaderRTXStart()` false: an off switch such as `-nonativeloader`, a removed loader), so no pane replaces the
map's breakable glass, no blast is wrapped and the broken-glass module is not loaded.
