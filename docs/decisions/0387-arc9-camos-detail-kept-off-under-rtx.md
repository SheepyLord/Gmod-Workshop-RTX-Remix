# 0387. ARC9 camos' detail texture kept off under RTX

- Status: Accepted 2026-12-10, for the coordinating session's brief from the QoL round of 2026-12-10 (its ARC9 checks
  in a copy of the public build 27128702 found an aimed red dot drawn black with the user's loadout; older than that
  round). Package only; on branch `claude/agitated-meninsky-3b744e`, nothing merged, pushed or published.
- Leaves [ADR 0135](0135-view-model-materials-and-arc9.md) and [ADR 0136](0136-arc9-scopes-path-traced.md)'s ARC9
  patch (`cl_arc9.lua`) as it is; this is a second ARC9 patch beside it.

## Context

The user's loadout: Gunsmith Reloaded's MP5 (`arc9_go_mp5`) with the Barska red dot (`csgo_optic_barska`), ARC9's
flat Desert Tan camo (`camo_arc9_base_flat_deserttan`) and the clock charm. Under RTX the Barska's body was pitch
black when aimed, and shaded with its markings at the hip and with the camo off. Measured in the copy of the public
build with ARC9 and Gunsmith Reloaded from the user's Workshop folder (runs `camoA`, `camoB`,
[report](../handover/arc9-camos-report.md)):

- **How ARC9 applies a camo.** A camo attachment has `CustomCamoTexture` (the flat ones an 8 x 8 DXT1 of one
  colour). ARC9 copies it onto the gun and every part model it draws, and two material proxies of its own,
  `CustomCamo` and `Arc9CustomCamoAdvanced` (`arc9/client/cl_matproxy.lua`), set the material's `$detail` to that
  texture at every bind of a part that carries a camo. The gun's and the parts' VMTs name the proxy and a
  `$detailblendmode 4` (the base's alpha picks the camo). The proxy recomputes the material only when it takes the
  camo away again. 85 of Gunsmith Reloaded's VMTs use it: its guns and its optics.
- **RTX sessions draw these with Source's fixed-function `VertexLitGeneric_DX7`** (`GetShader()` says so), where
  `$detail` is an extra pass that multiplies what is already drawn (`FixedFunctionMultiplyByDetailPass`), ignoring
  the blend mode.
- **Only aimed holosights.** ARC9 draws a holosight's body a second time with `render.SetBlend(0)` to mark where its
  reticle goes (`DoHolosight`, only while aiming); in RTX sessions the ARC9 patch draws holosights after the screen
  read that ends path tracing ([ADR 0136](0136-arc9-scopes-path-traced.md)), so that draw is rasterized over the
  path-traced image. With the camo's `$detail` set it put flat black over the Barska's and the EOTech's body
  (mean colour 2.6 of 255 where it is shaded at 18-35) and flat white over the Kobra's (254.8). With `DoHolosight`
  doing nothing the aimed Barska was shaded. The AK47 with the camo, aimed through its iron sights, and every gun at
  the hip drew correctly.
- **Not the computed state.** The aimed body was as black after the RTX fixes' detail remover computed the material
  without `$detail` (the proxy then sets it again at the next bind) as after a recompute while `$detail` was set.
  Only `$detail` at the draw mattered.
- **Nothing to lose.** The path-traced image never showed the camo: at the hip the sight's mean colour was the same
  with `$detail` kept off (59, 65, 70) as with it set (59, 64, 69). The RTX fixes already take `$detail` out of every
  material once (`cl_remove_detail_textures.lua`) and have the runtime ignore detail textures; ARC9's proxy put it
  back at every bind.
- `IMaterial:GetTexture` answers GMod's error texture, not `nil`, for an undefined texture variable of a shader that
  has it.

## Decision

A new RTX fixes patch, `patcher/addons/cl_arc9_camos.lua` (patch id `arc9_camos`, the patcher loads every file of
that folder), beside the ARC9 patch rather than in it, so it stays apart from work on `cl_arc9.lua`:

1. Once ARC9's camo proxies exist, their templates in `matproxy.ProxyList` and every material's proxy already made in
   `matproxy.ActiveList` get a wrapped `bind`: ARC9's own bind runs unchanged, then the variable that proxy sets
   (its `DetailResult`, `$detail` in every VMT seen) is undefined again. GMod copies the template for materials
   loaded later, so they are wrapped too; nothing is wrapped twice. When ARC9 adds its proxies again (a Lua reload),
   `matproxy.Add` is followed by the same wrapping.
2. The first time a bind left a camo's texture there (not the error texture), the material is recomputed once, in
   case it was computed while the camo was set; each time the guard is switched on again, once more.
3. `rtx_patcher_arc9_camos` (default 1) and the ARC9 patch's `rtx_patcher_arc9` switch it; off, ARC9's proxies behave
   as they always did. ARC9's other proxies and other add-ons' proxies are not touched. The status command
   `rtx_patcher_arc9_camos_status` prints whether it is on, how many proxies were wrapped and how many recomputes it
   made.
4. The RTX fixes run only in RTX starts (ADR 0206), so the game without RTX is unchanged.

Rejected: recomputing the material when the proxy sets `$detail` (the black did not depend on the computed state);
drawing holosights without their body pass (the reticle's stencil needs it); compositing the camo into the base
texture for the path tracer (render-target textures draw black under RTX, and a replacement would be one per camo
and part); doing this in the detail remover for every Lua proxy (it would check every proxy's material at every bind
for one weapon base's pattern).

## Consequences

- Aimed holosights with an ARC9 camo are shaded with their markings and reticle under RTX (Barska, EOTech, Kobra);
  guns and parts look as before, without the camo, as they always did under RTX.
- A bind of a camo material costs ARC9's own bind plus one `SetUndefined` (and two convar reads); a material is
  recomputed once per session (once more after each switch back on).
- Weapon bases other than ARC9 that set `$detail` from a Lua proxy are not covered; their proxy names would join
  `PROXIES`.
- The detail remover calls the material's `$detail` "removed" for almost every material with that parameter, since
  the error texture is truthy (261 of 269 at a map start in `camoA`), and recomputes each; noted, not changed here.
- Tests: `tools/tests/test_arc9_camos.py` with `arc9_camos_harness.lua` (ARC9's proxies, GMod's `matproxy` and the
  fixed-function material modelled; mutations of the guard fail it), the copy's runs `camoA` and `camoB` (the
  guard off and on in one session) and `camoC` (the package built from the branch, the guard as shipped).
