# init.lua

Pane server lifecycle, event adapters and property-only save/dupe support.

GMod server entity entry point. Initialize validates properties, registers state and builds frozen collision. Damage, physics and touch callbacks forward to the common server pipeline. PreEntityCopy stores a validated property modifier; duplicate/save restore starts intact with preserved geometry/kind/strength. Duplicates lose map-output ownership. May create/remove pane physics and broadcast through the server module; never creates server broken pieces or writes files directly.

This is a runtime Lua module, not a process: it has no exit code. Engine/load errors propagate to the caller. See the glass README for the full setting and frame contract.

Without RTX ([ADR 0395](../../../../../docs/decisions/0395-without-rtx-the-whole-package-stands-down.md)): its first line marks the class `NativeLoaderStandDown`, with a type and
base so that the game hands the table to Lua's registration instead of refusing it with a console line, and returns;
the companion keeps it out of the game (`PreRegisterSENT`).
