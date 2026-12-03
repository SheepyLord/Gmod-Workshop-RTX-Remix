# 0318. The load accelerator without RTX as an opt-in

- **Status** Accepted 2026-12-02. The user approved the design with “With Codex, please built all items recorded in the loader-next-designs.md”.
- **Scope** One accelerator add-on, its two binary modules and the player’s loader configuration.

## Context

ADR 0140 requested faster lookups. In an RTX-off start the loader filters the runtime owner’s add-ons, and the accelerator checks for a live RTX session before it requires its module. A native-code exception needs explicit local consent and a fresh check of the files it would expose. [Accelerator](0140-the-load-accelerator.md) · [Add-on filtering](0013-rtx-only-addons-hidden-without-rtx.md)

## Decision

`load_accelerator.without_rtx` is a schema-1 Boolean with default `false`. With it set to `true`, a start with an active committed generation may grant acceleration when `remix.enabled` is false or the player supplied the exact RTX-only launch option `-nortx`. This checkout had a switch for the whole loader and no separate RTX-only launch switch. The activation planner now records explicit RTX-off intent for both startup and preview. Activation failure, absence of a runtime and pending recovery grant nothing.

The grant covers `garrysmod/addons/nlloadaccel` and exactly `garrysmod/lua/bin/gmcl_nlfsaccel_win64.dll` and `garrysmod/lua/bin/gmsv_nlfsaccel_win64.dll`. The first committed runtime selected by activation must be the RTX package and pass the client catalog’s existing native source allowlist. Its generation must own both DLLs and the accelerator autorun. Every file in the folder must belong to the same owner. The loader matches each actual directory entry to exactly one journal record and checks its size and SHA-256 through the opened file handle. Two names differing only in case cannot satisfy one record. Extra entries, missing files, links, other owners, duplicate paths and additional native dependencies for either DLL withhold the grant. Verified files are kept open with read sharing until the game exits. [Grant verification](../../loader/proxy/accelerator_grant.cpp)

The actual marker is a new delete-on-close file next to the RTX session marker, named `accelerator-<pid>-<creation-time>.txt`. Lua reads the schema, inactive outcome, process identity and `accelerator-without-rtx` capability from its loader report. It asks the game’s filesystem for that exact marker below the ordinary file `native-loader/status.json`. Only the granting process maps this one virtual search to its held marker. A sibling process or stale file can be seen in the real directory but cannot appear as a child of the report it just read. A missing array means no capability. Only the accelerator’s folder is exempted from the RTX add-on filter. The permission adds no content package, other add-on folder, native dependency or runtime.

The RTX companion’s menu script runs from its verified RTX client bootstrap. An RTX-off session has no independent accelerator menu script. The grant is ready at startup and the first server or client autorun adopts it. This limits acceleration of the first map’s early reads compared with the menu-start proposal. The existing module switch, the one-start crash guard and the index self-test still apply. The three loader off switches (`-nonativeloader`, `NATIVE_LOADER_DISABLE=1`, `native-loader/disable`) stop grant creation. The enabled config switch also remains a prerequisite. [Menu entry](../../companion/nativeloader/lua/nativeloader/menu/load_accel.lua.md) · [Autorun](../../fs_accel/addon/lua/autorun/!!!!!nlloadaccel.lua.md)

## Consequences

Released 0.16.0 can use the updated package in its normal RTX sessions. Its reports have no accelerator capability, and its strict parser requires omitting the new config sections. The shipped default config and the package manifest need no changes. Both synthetic startup routes exercise the folder listing, held marker, failed activation, same-size edits and the three off switches. LuaJIT exercises the real autorun’s decision and module switch. A future engine file search the loader cannot recognize leaves the virtual query unanswered. [Synthetic tests](../../loader/proxy/tests/accelerator_grant.py.md) · [Lua tests](../../tools/tests/test_load_accel.py.md)

## Alternatives considered

Exposing the whole package or starting the RTX companion in vanilla would also authorize unrelated code. Reading only a marker or a saved status would let another game in the same installation borrow it. Loading a native helper to check the grant would run native code before verifying permission.
