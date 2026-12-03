# 0329. The RTX fixes tell the 64-bit game by its architecture

- **Status** Accepted 2026-12-03: the user's report of the same day ("The lights menu went missing in the RTX remix
  menu"); a fix of what the fixes always meant, so no choice of the user's was needed.
- **Scope** The RTX fixes' Lua in the package (`packages/fixes`, the `remixbinary` add-on): 30 files. No native module,
  loader or runtime change.

## Context

The RTX fixes' Lua told the 64-bit game, where the binary module and the Remix API run, from the old 32-bit one by
GMod's `BRANCH` global: `BRANCH == "x86-64" or BRANCH == "chromium"`. 34 such tests gated the Remix API lights and
their Lights pages, the API flashlight (and, inverted, the non-API flashlight), ToPBR, Imported game PBR,
Auto-Categorization, the material fixes, the material pipeline's Lua side and the light entity's and sky editor's menus.

`BRANCH` names the Steam beta the player's account has chosen for the game, not the build: it says "unknown" on the
public (default) branch. Earlier sessions measured "x86-64" in a copy of the public build ([RESEARCH.md](../RESEARCH.md)),
but the account was on the x86-64 beta then. Measured on 2026-12-03 with the account on the public branch, in a copy of
the public build (25375506) without the loader: `BRANCH` "unknown", `jit.arch` "x64".

The user's game moved to the public branch that morning (Steam's content log), with loader 1.0.4/1.0.5, which run
there (ADR 0308). From that start every gate above was closed: the Lights category stayed empty, the Rendering category
lost ToPBR, Imported game PBR and Auto-Categorization, the non-API flashlight ran instead of the API one, and
`cl_rtx_settings.lua`, taking the game for 32-bit, saved `rtx_lightupdater 1` (the Remix API lights off) at each start.

## Decision

- Every one of the 34 tests becomes `jit.arch == "x64"`: the LuaJIT build the game runs is 64-bit on every branch that
  has the 64-bit game (x86-64, chromium, public, prerelease, dev) and 32-bit only in the old 32-bit game.
- `cl_rtx_settings.lua` puts `rtx_lightupdater` back to 0 once, in a 64-bit game whose `BRANCH` is neither "x86-64" nor
  "chromium", and records it in `rtx_lightupdater_branch_reset` (saved, 1 after the reset). There the switch was hidden
  (the page took the game for 32-bit) and forced at each start, so a 1 there was never the player's choice; on the x86-64
  beta a 1 is, and stays.
- A test (`test_fixes_selection.py`) fails on a `BRANCH` test for the 64-bit game in the add-on's Lua again; the settings
  harness plays the public branch.

## Consequences

- On the public branch the Lights pages, ToPBR, Imported game PBR, Auto-Categorization, the API flashlight and the
  material fixes are back, and the Remix API lights light the map again after the one reset. Measured in a copy of the
  public build with the package built from this change: 24 `PopulateToolMenu` hooks (15 with the published package),
  `rtx_lightupdater` 0 and the reset recorded after a start that began with the forced 1.
- A player on the public branch who had turned the light updaters on deliberately on the x86-64 beta before moving gets
  them off once; the Base Options page shows the switch again.
- The x86-64 beta is unchanged.

## Alternatives

- **Test the layout, as the companion's branch notice does** (`garrysmod/bin/win64/lua_shared.dll`): it tells the two
  engine lines apart, which these gates do not need; every 64-bit game has the module and the API.
- **Add "unknown", "prerelease" and "dev" to the list**: a list of beta names breaks again with the next beta.
