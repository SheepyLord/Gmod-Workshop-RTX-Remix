# 0425. A warning when Texture detail is below High

- **Status** Proposed 2026-12-18 (package only), from the coordinating session's brief after a player's report of grey,
  noisy water on gm_poolrooms, which Garry's Mod's Texture detail at Medium caused. The coordinating session merges it
  on the user's word.
- **Scope** The companion's menu script `nativeloader/menu/requirements.lua` ([ADR 0335](0335-the-minimum-specification-and-gmods-warnings-under-rtx.md)'s
  RTX Remix tab), its translations and its LuaJIT harness. No loader, runtime or native module change.
- **Number** 0425. 0424 is left for the Poolrooms fix's decision, numbered 0423 on its unmerged branch
  (`claude/practical-torvalds-c34449`), which `main`'s 0423 took.

## Context

**What Texture detail does.** Garry's Mod's Texture detail (Options > Video > Advanced... > Texture detail) is the
convar `mat_picmip`: -1 Very High, 0 High, 1 Medium, 2 Low. Above 0 the game skips that many top mips of every texture
whose VTF lacks the flag `TEXTUREFLAGS_NOLOD`. The Remix runtime hashes the top mip the game uploads (XXH64 of its
pixels), so below High every texture without that flag reaches Remix under another hash. Every Remix replacement keyed
by a game texture's hash then stops matching: map remasters' materials and PBR, ToPBR's maps, the package's texture
categories in `rtx.conf`. The package's own tag textures (RTX Water's and the Poolrooms remaster's) carry the flag on
the Poolrooms fix's branch (its report: `docs/handover/poolrooms-water-report.md` there); the game's own textures
cannot.
Nothing in the package, the loader or the runtime sets `mat_picmip`, and Lua cannot: `client.dll` lists it among the
convars Lua's `RunConsoleCommand` refuses ([RESEARCH](../RESEARCH.md), the note on Source's preload pass).

**What the game says about it.** Nothing. GMod's Problems window (`garrysmod/lua/menu/problems/problems.lua` of the
public build 27128702) checks once at the menu's start for HDR and three shader models, and every second for
`mat_hdr_level`, `mat_bumpmap`, `mat_specular`, `gmod_mcore_test`, `voice_fadeouttime`, `mat_viewportscale`, the screen
size, `cl_*speed` and the DirectX level; none is `mat_picmip`, and its phrases (`resource/localization/en`) have no
problem about texture detail. ADR 0335 leaves eight of those warnings out in RTX starts (shaders, HDR, the DirectX
level, specular reflections, bump mapping, multicore rendering): none concerns texture detail, and GMod's
`mat_hdr_level` check, which it keeps, is not raised under RTX ([RESEARCH](../RESEARCH.md), ADR 0335's section).

## Decision

1. **The RTX Remix tab warns while `mat_picmip` is above 0.** The menu script reads it with `GetConVarNumber`, as a
   whole number cut towards zero as the engine reads it (a value it cannot read counts as High). The warning is the
   tab's first group, **Texture detail**, a red box with:
   - the level: "Texture detail is set to Medium", or "... Low" for 2 and above (the game's dialog shows Low there);
   - one sentence on what breaks: below High the game loads its textures at a smaller size, so RTX materials and the
     PBR of maps no longer match them;
   - where to change it: Options > Video > Advanced... > Texture detail, High or Very High, then load the map again;
   - **Dismiss**.

   In the six languages the option, its values and the menu path are the game's own words (GameUI's
   `GameUI_Texture_Detail`, `GameUI_High`, `GameUI_Ultra`, `GameUI_Medium`, `GameUI_Low`, `GameUI_Video`,
   `GameUI_AdvancedEllipsis`, and the main menu's `options`), so a player finds them in the dialog.
2. **No button sets it.** Lua's `RunConsoleCommand` refuses `mat_picmip` in the client realm; the menu realm, where the
   tab runs, was not tried. Setting it from the tab would also change a setting every Garry's Mod install of the user
   shares (`HKCU\Software\Valve\Source\garrysmod\Settings`) under the running renderer. Telling the player where the
   option is keeps the choice theirs: a player on a smaller graphics card may lower it on purpose.
3. **It is counted like ADR 0335's warning.** While it is on and not dismissed, the main menu's warning sign counts one
   more at GMod's yellow (severity 1), and the sign opens the window on the RTX Remix tab (Lua errors still first). The
   two warnings count separately, each with its own Dismiss. Dismiss is kept for the level shown (the menu cookie
   `nativeloader.texture-detail-notice`, `dismissed:medium` or `dismissed:low`): a player who goes lower later is
   warned again, and one who comes back to a dismissed level is not.
4. **A change shows within a second.** The script checks the setting every second, as GMod checks its own settings: a
   change in the game's video options while the menu runs adds or removes the count, redraws an open RTX Remix tab and
   prints a console line.
5. **Not a GMod problem.** Raising it with GMod's `FireProblem` would list it in GMod's own Problems tab without a
   Dismiss, among GMod's settings; ADR 0335 put RTX Remix's warnings in its own tab, and so does this one.
6. **For tests and reports**, `nativeloader_requirements` prints the Texture detail and the warning's state and lists
   GMod's own problems by id, `nativeloader_requirements_open gmod` opens the window on GMod's Problems tab, and
   `nativeloader_requirements_reset` counts both warnings again.

## Consequences

- A player at Medium or Low sees one more on the warning sign at every RTX start, and the tab says what to change,
  until they raise the setting or dismiss the warning. Nothing pops up and nothing is blocked; without RTX the script
  never runs.
- At High or Very High the tab is as it was.
- The Poolrooms fix's flag keeps RTX Water and the remaster's own surfaces right at every level; this warning covers
  what no flag can.
- If GMod renamed `mat_picmip` or the options dialog, the menu would read 0 and never warn, or the words would need
  new translations; nothing else would be affected.
