# 0425. Texture detail raised to High for an RTX session, and a warning where it is not

- **Status** Accepted 2026-12-18 (package only), from the coordinating session's brief after a player's report of grey,
  noisy water on gm_poolrooms, which Garry's Mod's Texture detail at Medium caused, and the user's answer relayed the
  same day to "Should RTX starts raise Texture Detail only when it's below High and only for the session, or always
  set it to High?": "Only when below High". Merged into `main` and published on the user's "Merge and publish" the same day, with
  [ADR 0426](0426-tag-textures-keep-their-hash-at-every-texture-detail.md)'s fix of the tag textures.
- **Scope** The companion's menu script `nativeloader/menu/requirements.lua` ([ADR 0335](0335-the-minimum-specification-and-gmods-warnings-under-rtx.md)'s
  RTX Remix tab), its translations and its LuaJIT harness. No loader, runtime or native module change.
- **Number** 0425. `main` took 0423 and 0424 while this branch was open; the Poolrooms fix's decision, 0423 on its
  branch (`claude/practical-torvalds-c34449`), became [0426](0426-tag-textures-keep-their-hash-at-every-texture-detail.md)
  at the merge.

## Context

**What Texture detail does.** Garry's Mod's Texture detail (Options > Video > Advanced... > Texture detail) is the
convar `mat_picmip`: -1 Very High, 0 High, 1 Medium, 2 Low (the convar takes -10 to 20). Above 0 the game skips that
many top mips of every texture whose VTF lacks the flag `TEXTUREFLAGS_NOLOD`. The Remix runtime hashes the top mip the
game uploads (XXH64 of its pixels), so below High every texture without that flag reaches Remix under another hash.
Every Remix replacement keyed by a game texture's hash then stops matching: map remasters' materials and PBR, ToPBR's
maps, the package's texture categories in `rtx.conf`. The package's own tag textures (RTX Water's and the Poolrooms
remaster's) carry the flag on the Poolrooms fix's branch (its report: `docs/handover/poolrooms-water-report.md`
there); the game's own textures cannot. Nothing in the package, the loader or the runtime set `mat_picmip`.

**What the game says about it.** Nothing. GMod's Problems window (`garrysmod/lua/menu/problems/problems.lua` of the
public build 27128702) checks once at the menu's start for HDR and three shader models, and every second for
`mat_hdr_level`, `mat_bumpmap`, `mat_specular`, `gmod_mcore_test`, `voice_fadeouttime`, `mat_viewportscale`, the screen
size, `cl_*speed` and the DirectX level; none is `mat_picmip`, and its phrases (`resource/localization/en`) have no
problem about texture detail. ADR 0335 leaves eight of those warnings out in RTX starts (shaders, HDR, the DirectX
level, specular reflections, bump mapping, multicore rendering): none concerns texture detail, and GMod's
`mat_hdr_level` check, which it keeps, is not raised under RTX ([RESEARCH](../RESEARCH.md), ADR 0335's section).

**Who may set it, and where it is kept** (measured and read on 2026-12-18, [RESEARCH](../RESEARCH.md), "Texture detail
in GMod's menu, and the game's words for it"):

- GMod refuses `mat_picmip` to client Lua's `RunConsoleCommand` (the list in `garrysmod/bin/client.dll`), but the menu
  realm's `RunConsoleCommand` has its own, shorter list (`garrysmod/bin/menusystem.dll`, `IsConCommandBlocked`), which
  leaves it out on the x86-64, public and dev builds alike; GMod's own menu runs `RunConsoleCommand` for its Quick
  fixes (`mat_hdr_level 2`, `mat_bumpmap 1`).
- The value is kept in `HKCU\Software\Valve\Source\garrysmod\Settings` (`mat_picmip`, a DWORD; -1 is 4294967295), which
  every GMod install of the user shares, and the game reads it at every start. Only `mat_savechanges` writes it, which
  the video options run when the player applies them. A value set on the command line or the console, and a normal
  quit, leave it as it was (a vanilla start polled four times a second; `config.cfg` holds no `mat_picmip`).
- Set at the main menu, the value holds for every map loaded afterwards: gm_construct's 204 base textures all loaded
  at full size after a raise from Medium, against 203 of 204 at half size without it.

## Decision

1. **An RTX start raises Texture detail to High for the session when it is below High.** The companion's menu script,
   which the RTX client module runs once in the menu realm of an RTX start, reads `mat_picmip` with
   `GetConVarNumber` (a whole number cut towards zero, as the engine reads it; a value it cannot read counts as High)
   and, above 0, sends `RunConsoleCommand("mat_picmip", "0")` once, before anything is counted on the warning sign.
   Very High and High are left alone. Since only `mat_savechanges` writes the setting, the player's saved setting
   stays as it was, and nothing needs putting back at the quit; the next RTX start raises it again.
2. **No native code.** The engine guard could set the convar through the engine's console-variable interface, but the
   two engine lines expose different versions of it (`VEngineCvar004` on the public and dev builds, `VEngineCvar007` on
   x86-64), and the menu realm may set it already. The raise lives where the tab and its translations are.
3. **The tab says so in one line**, first in the RTX Remix tab: "RTX Remix set Texture detail to High for this
   session; your saved setting is unchanged." Nothing is counted on the warning sign.
4. **The player's change is the player's choice.** A change after the raise (in the game's video options or the
   console) is never undone in that session. The player's latest level in that session, when it is below High, is kept
   in the menu cookie `nativeloader.texture-detail-kept` and not raised at later starts while the game starts at that
   level (back at High or above keeps nothing; another level below High is raised; `nativeloader_requirements_reset`
   forgets it).
5. **A warning where it is not raised**: the raise failed (no `RunConsoleCommand`, or the level not at High within 3 s:
   the engine runs a command on its next frame), the player lowered it again, or a kept level. The tab's Texture detail
   group then warns as ADR 0335's warning does: a red box with the level ("Texture detail is set to Medium", or Low for
   2 and above, as the game's dialog shows), one sentence on what breaks ("Below High, the game loads its textures at
   a smaller size, so RTX materials and the PBR of maps no longer match them."), where to change it ("Set Options >
   Video > Advanced... > Texture detail to High or Very High, then load the map again.") and a **Dismiss** of its own,
   kept for the level (`nativeloader.texture-detail-notice`, `dismissed:medium` or `dismissed:low`). While it is on and
   not dismissed, the main menu's warning sign counts one more at GMod's yellow (severity 1), apart from the minimum
   specification's warning, and the sign opens the window on the RTX Remix tab (Lua errors still first).
6. **Checked every second**, as GMod checks its own settings: the raise taking hold, failing or being changed, and a
   change in the game's options while the menu runs, are counted at once, redraw an open RTX Remix tab and print a
   console line.
7. **In six languages, with the game's own words.** The option, its values and the menu path are GameUI's
   (`GameUI_Texture_Detail`, `GameUI_High`, `GameUI_Ultra`, `GameUI_Medium`, `GameUI_Low`, `GameUI_Video`,
   `GameUI_AdvancedEllipsis`) and the main menu's (`options`), so a player finds them in the dialog.
8. **Not a GMod problem.** Raising the warning with GMod's `FireProblem` would list it in GMod's own Problems tab
   without a Dismiss, among GMod's settings; ADR 0335 put RTX Remix's warnings in its own tab, and so does this one.
9. **For tests and reports**, `nativeloader_requirements` prints the Texture detail with what this start did about it
   and lists GMod's own problems by id, and `nativeloader_requirements_open gmod` opens the window on GMod's Problems
   tab.

## Consequences

- A player whose saved Texture detail is Medium or Low gets High in every RTX start, with full-size textures from the
  first map, and the one line in the tab; starts without RTX keep their setting, and so does the setting itself.
- If the player applies the video options during an RTX session, the game saves what the dialog shows, High included:
  that is a save the player made, and the next start reads it.
- A player who wants a lower level under RTX (a small graphics card) lowers it during a session: it is kept for later
  starts, and the warning, which they can dismiss, says what it costs.
- The Poolrooms fix's flag keeps RTX Water and the remaster's own surfaces right at every level; the raise covers the
  game's own textures in RTX starts.
- If GMod added `mat_picmip` to the menu realm's refused commands, the raise would fail and the warning would show; if
  it renamed the convar or the dialog, the menu would read 0 and do nothing, or the words would need new translations.
