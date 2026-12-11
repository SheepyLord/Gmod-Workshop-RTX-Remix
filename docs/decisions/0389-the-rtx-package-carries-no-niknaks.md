# 0389. The RTX package carries no NikNaks

- **Status** Accepted 2026-12-11: the user's decisions of that day. A side chat relayed their request "remove NikNak
  code from our addon's package. If user subscribed to NikNak, the addon should still work by calling NikNak methods,
  if not subscribed, the addon should also still work by falling back to binary module functions", which they amended:
  "If user have NikNak subscribed, it is fine. If not, we have to follow the rule that we can not ship any derivation of
  NikNak in our workshop addon." Their answers to the questions that followed: the bundled NikNaks leaves the package
  now; players without NikNaks keep "a fully functional Remix experience", on a subscription-less server and in a test
  setup too; the fixes get their own map interface (the next decision, ADR 0390); NikNaks is already listed under the
  RTX item's Required Items.
- **Scope** The fixes part (`packages/fixes`: the NikNaks add-on removed, the fallback's table), `tools/package_fixes.py`
  (`RETIRED_ADDONS`), the render guard's list of the package's own Lua. No loader, runtime or native module change.
- **Supersedes** [ADR 0388](0388-the-rtx-fixes-read-the-map-without-niknaks.md)'s "The bundled NikNaks stays as it is".

## Context

- The RTX fixes' Lua reads each map with NikNaks, a Lua library by Nak2 (Steam Workshop item 2861839844,
  <https://github.com/Nak2/NikNaks>). The fixes fork carries it as a submodule, and the fixes part held that copy,
  NikNaks 0.73 (upstream `3ff7b4d`), as the add-on `garrysmod/addons/niknaks`, which the loader deployed into every
  player's game. The dependency came with the fixes' code; none of this project's own code calls NikNaks.
- NikNaks' licence is BSD-3-Clause with a fourth clause: redistribution in the Steam Workshop, with or without
  modification, needs the author's specific prior written permission. Its README asks an add-on that needs NikNaks to
  list the official item under Required Items, and its loader's header says it may not be re-uploaded.
- ADR 0388's fallback copies no NikNaks code. Against NikNaks 0.73's Lua, 73 of the fallback's 4,280 runs of 8 tokens
  (comments left out) also occur there, none of 16; the longest shared run is 14 tokens, a `bit.band` contents test;
  the shared runs are one-line accessors and Lua idioms. The fixes module's reader shares 27 of 9,509 and 6 of 5,643 runs
  of 8 tokens with it, generic arithmetic and `Vector` calls. But the fallback stands in for NikNaks by name: the global
  `NikNaks`, NikNaks' method names and object fields (`PropType`, `__bmodel`, `LightingOrigin`), and 0.73's answers on
  purpose.
- The Workshop's NikNaks is 0.98. Every method the fixes call that 0.73 defines (56) is defined in 0.98, and so is
  `NikNaks.ModelMaterials`.
- Both versions' loaders compare `NikNaks.VERSION > version` when a global `NikNaks` exists. The fallback's table had no
  `VERSION`, so a real NikNaks loaded after it (another add-on's `require("niknaks")` with `rtx_niknaks_fallback 1`, or
  an add-on that brings NikNaks under another path) stopped with a Lua error.

## Decision

- **No NikNaks in the package.** The fixes part holds no NikNaks, and `tools/package_fixes.py` leaves out an add-on
  named `niknaks` (`RETIRED_ADDONS`, as for the retired glass add-on), so a later import of the fixes fork, where NikNaks
  is a submodule, cannot bring it back.
- **NikNaks from its own Workshop item.** The RTX item lists NikNaks under Required Items (the user's setting), so
  Steam offers it with a subscription to the RTX package; ADR 0388's main-menu note still invites accounts that do not
  subscribe. With NikNaks loaded (a subscription in a game the player hosts, a server that sends it), the fixes use it
  as before: now the Workshop's version, 0.98, since no older copy comes with the package.
- **Without it, the fixes' own reader.** Until the next decision replaces it, ADR 0388's fallback serves the fixes
  where NikNaks does not load. Its table now has `VERSION` and `Version` 0, so a real NikNaks loaded later takes over.
- **The render guard's list** of the package's own Lua drops NikNaks' 39 files.

## Consequences

- An updated game loses the NikNaks the loader deployed: the loader deletes the files it placed once no generation
  names them, if they are unchanged (`Act::remove` in `loader/core/src/deploy.cpp`), and leaves a player's own copy
  that it had adopted, byte for byte the same (`Act::drop`).
- Players without a NikNaks subscription now run on the fixes' reader instead of NikNaks 0.73. ADR 0388's three known
  differences apply to them: `GetTextures` keeps the map's first material name, `SurfaceTraceLine` finds the first face
  a line meets, and 12 of 1,916 displacement and leaf pairs differ on gm_construct.
- Add-ons that need NikNaks and relied on the RTX package's copy need the subscription, as in a game without RTX.
- On a server that blocks client Lua, no part provides `includes/modules/niknaks.lua`, so the RTX client module's
  initializer hands the package's `require("niknaks")` to the game's own `require`: the server's NikNaks when it sends
  one, the fixes' reader otherwise.

## Alternatives

- **Keep shipping NikNaks with the author's written permission**, which the fourth clause allows: the user chose to
  resolve it without.
- **No reader at all without NikNaks**, the fixes' map features off: the user wants a full Remix experience without the
  subscription.
- **ADR 0388's fallback for good**: it shares no code but is shaped after NikNaks; the user chose the fixes' own map
  interface (ADR 0390).
