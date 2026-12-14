# dts_bootstrap.lua

R20-C packaged Dynamic Toolgun Screen autorun adapter. `workshop.json` substitutes this for the
part's original autorun and attaches that original byte-for-byte as
`dynamic_toolgun_screen/nl_original_init.lua`. Its thirteen language catalogs and implementation
remain unchanged. A previously loaded standalone's `DTScreen.Loaded` skips repeat client startup;
server registration also happens once, including delivery of the private original initializer.
Works in both ordinary and verified multiplayer include environments. No disk/settings writes,
new network messages or process exit code. Missing original initializer is a normal Lua error.

Without RTX ([ADR 0395](../../../../docs/decisions/0395-without-rtx-the-whole-package-stands-down.md)): its first line returns in a start where this machine's loader did not start RTX,
so the bundled screen does not replace the tool gun's screen or wrap notifications there; its tool is kept out by
the companion (`PreRegisterTOOL`).
