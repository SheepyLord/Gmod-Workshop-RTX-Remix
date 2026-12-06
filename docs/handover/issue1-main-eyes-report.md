# Source eyes on the default branch: GitHub issue 1 again (2026-12-06)

The user's report: "Iris on character are not displayed. Commit and deploy fix." Issue 1 was fixed for the x86-64
branch on 2026-11-14 ([ADR 0220](../decisions/0220-source-eyes-show-their-irises.md),
[report](issue1-eyes-report.md)); the user's field game has run the default (public) branch since 2026-12-03 (Steam's
`content_log.txt`: "beta changed: public", build 27128702 since 15:34 that day).
[ADR 0341](../decisions/0341-the-eye-shaders-find-the-rtx-fixes-on-every-engine-line.md).

## Reproduced

`out/issue1b`: `probe_eyes.lua` puts Alyx, Barney, Kleiner and a citizen (`models/humans/group01/male_07.mdl`) as client
models in front of the spawn, each looking at the camera, and takes a close-up of each face; `run_eyes.ps1` runs it
under the shared PoC lock on a hidden desktop with a given RTX package (`allow.local`), the install's `config.json` and
cfg files put back afterwards (the default-branch copy's loader installed for the run and uninstalled after it, the
copy verified vanilla against its depot manifests).

With the published package `0.0.0-dev.20261205080948+4b1302bf`: in the x86-64 PoC every face shows its irises; in the
copy of the default branch's build (`GarrysMod_Main`, build 25375506) every eye is a white ball.

## Cause

Both games load the package's `stdshader_dx6.dll` (the loader's override: "override stdshader_dx6.dll: redirected").
That fixed-function shader DLL asks the fixes' client module for the iris TexGen with
`GetModuleHandleA("gmcl_RTXFixesBinary_win64.dll")` and `GetProcAddress("RTX_SetEyeTexGenState")` (its strings). The
x86-64 branch loads that module; the default, prerelease and dev branches load `gmcl_RTXFixesBinaryMain_win64.dll`
(ADR 0309), so the lookup found nothing, no eye got the TexGen by which the runtime recognizes an eye, and every Source
eye was drawn as a plain sclera. Not a change of the last days: `main`'s commits since 2026-12-05 touch no eye path.

## The fix

The engine guard (`engine_guard/eye_alias.h`, every realm, the menu's first) points the fixes' `stdshader_dx6.dll`'s
`GetModuleHandleA` import at a lookup that answers `gmcl_RTXFixesBinary_win64.dll` with
`gmcl_RTXFixesBinaryMain_win64.dll` when the former is not loaded and passes every other call through. Only a shader DLL
that holds the helper's name is changed, the module pins itself first, the second copy leaves the slot alone.
`nlengineguard.eye_alias` and `EyeAlias()` report it. The engine guard's two modules were rebuilt and imported
(`repo_builds.py refresh`: `gmcl_` `a2cfe135...`, `gmsv_` `6cafe13f...`).

## Checked

- `nl_engine_guard_eye_tests` (its own process, stand-ins in `eye_fakes/`): before the alias the stand-in shader finds
  no module; after it the default branch's stand-in helper is called, every other lookup is the original's, a second
  install changes nothing, the x86-64 branch's stand-in is found first once it is loaded, and a module without the
  helper's name is left alone. The engine guard's other three test programs pass.
- In the game with the branch's package `0.0.0-dev.20261206215624+8cf92ea4`: the default branch's copy shows all four
  characters' irises (`before-after.jpg`: before, after, and the x86-64 PoC after); the x86-64 PoC with the same package
  is unchanged.

Published from `main` `75752c1b` (the full Release gate passed) as **0.0.0-dev.20261206221420+24dfa550**.

Not covered: the field game (it gets the published package at its next start), the dev and prerelease builds (the same
module name as the default branch's), models other than HL2's (the same shader path).
