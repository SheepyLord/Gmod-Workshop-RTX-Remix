# 0341. The eye shaders find the RTX fixes on every engine line

- **Status** Accepted 2026-12-06: the user's "Iris on character are not displayed. Commit and deploy fix" (GitHub
  issue 1, fixed for the x86-64 branch by ADR 0220, back on the default branch). Package only.
- **Scope** The engine guard (`gmcl_`/`gmsv_nlengineguard_win64.dll`, the fixes part).

## Context

Under RTX the RTX fixes' fixed-function `stdshader_dx6.dll` draws every Source eye: the sclera on stage 0, the iris on
stage 1 with its projection tagged for the runtime, and it asks the fixes' client module to write stage 1's
camera-space TexGen, which is how the runtime recognizes an eye (ADR 0220). The shader DLL finds that module with
`GetModuleHandleA("gmcl_RTXFixesBinary_win64.dll")` and the helper with `GetProcAddress("RTX_SetEyeTexGenState")`
(both names are in its strings). Since ADR 0309 the default, prerelease and dev branches load the fixes' second build,
`gmcl_RTXFixesBinaryMain_win64.dll`: the lookup finds nothing, no eye gets its TexGen, and every Source eye is drawn as
a plain white sclera. The user's field game moved to the default branch on 2026-12-03.

Measured in a copy of the default branch's build (`GarrysMod_Main`) and the x86-64 PoC with the published package
`0.0.0-dev.20261205080948+4b1302bf`: Alyx, Barney, Kleiner and a citizen as client models looking at the camera show
their irises on the x86-64 branch and white eyeballs on the default branch. Both games load the package's
`stdshader_dx6.dll` (the loader's override, ADR 0010); only the fixes module's name differs.

The shader DLL ships prebuilt in the fixes part, without its source here; renaming the default branch's module would
break its loading by Lua (`require` names the file).

## Decision

The engine guard, loaded in every realm of an RTX start (the menu's first), points the loaded `stdshader_dx6.dll`'s
import of `GetModuleHandleA` (its import address table slot, one aligned pointer store) at a function of its own. That
function calls the original; when the name asked for is `gmcl_RTXFixesBinary_win64.dll` and no such module is
loaded, it answers with `gmcl_RTXFixesBinaryMain_win64.dll`. Every other call is passed through unchanged, so on the
x86-64 branch, where the asked module is loaded, nothing changes. Only a `stdshader_dx6.dll` that holds the helper's
name is changed (the fixes' build); the game's own is left alone. The module pins itself before the store, so the
function stays loaded as long as the shader DLL can call it; the second copy finds the slot already pointing into an
engine guard module and leaves it. `nlengineguard.eye_alias` says how the install went, `EyeAlias()` counts the
lookups answered.

## Consequences

- Source eyes show their irises on the default, prerelease and dev branches with the RTX fixes' default-branch build,
  as on the x86-64 branch since ADR 0220.
- Any other module the shader DLL looks up behaves as before; no other module's imports are touched.
- A later fixes build that renames either module, or a shader DLL that finds the module another way, leaves the
  alias inert (`eye_alias` says why) rather than wrong.
