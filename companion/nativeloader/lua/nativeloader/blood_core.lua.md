# blood_core.lua

Client controller for Blood Overhaul RTX's 26 patterns (eight original, eighteen generated). Keeps the existing archived
`bloodoverhaul_*` controls and twelve colour schemes, custom RGB, size, variety and droplet tint.
Pattern materials are lazy: only used shapes load and only these retint after a setting changes.
`BO.Prepare(code, index, place)` loads one ahead of its use, a material at the end of each frame, and calls `place` once it
is there; `BO.Ready` says whether that is needed. Loaded at the first landing of a drop, a pattern held a frame up for
some 25 ms, 26 times in the first fights of a map (ADR 0520).
Red, yellow/antlion, green/zombie and worker colours have separate materials, so changing a stock
colour never retints another family. The realistic scheme retains distinct stock species colours.

Wraps `util.DecalEx` once via the early bootstrap, replacing only incoming `decals/blood1..8` and
`yblood1..6` (including subrect names). With enable off it forwards every argument exactly. No stock
PCF is replaced. The part supplies stock-name VMT/VTF resources by permission (ADR 0124). Uses world/model decal
materials and live material tint, which survives Remix's replacement albedo. Original shapes lead
the list, so variety off preserves the requested bloodN/ybloodN pattern. The existing
`bloodoverhaul_apply`, `_test`, `_reset` commands remain. Test explicitly paints two unbudgeted
sample splats at the crosshair; normal impacts have their own hard stain budget.

The existing droplet-recolour setting also redirects another Lua add-on's `CLuaEmitter:Add` calls
with these exact blood/yblood material names to the new owned droplet and current palette. Other
particle materials and disabled settings pass through. External add-ons keep their own budgets.
Recolouring uses the returned particle's standard SetMaterial method, so generic observers see the
actual replacement even when their Add wrapper surrounds the mixer.
When the player selects Source or its shaders still draw, both the external particle and decal
wrappers forward calls unchanged. The separate palette and restoration controls for installed
stock materials continue to work across the switch.

`BO.ImpactSample(code)` returns the family code, one variation index and the drop's byte RGB.
The water query, liquid and sprites use this sample. Rainbow chooses once per impact when variety
is enabled and uses the first pattern otherwise. A flat colour still allows separate stain shapes.
`BO.DropColour(code, index)` honours the droplet recolour setting again on palette changes.
`BO.ModelPattern` returns a ready world decal only if the corresponding model material
also accepted this palette. A missing or incompatible pair keeps the engine's own model mark.
`BO.StockWorld(code, index)` identifies a painted map subrect that still uses the expected
neutral texture and LightmappedGeneric shader, including the DX6 variant. A foreign shader,
shared Subrect or later texture change keeps the game's mark.

Reads client settings and included shape/scheme tables; writes only in-memory material variables.
No networking, game files, native options or exit code. Errors are ordinary GMod Lua errors.

Also recolours the engine's blood/yblood subrect and flesh/alienflesh/antlion world/model materials
the original add-on recoloured. Stains and base DecalModulate VMTs keep their source textures/PBR.
Each changed material snapshots its base texture and effective tint first; master off restores them
and performs no further painting. Re-enabling snapshots the new baseline, including other add-ons'
changes made while disabled. InitPostEntity and a zero-delay callback cover native C++ decals before
a Lua mixer call. Skip foreign shaders/Subrect parents safely; never alter their shared variables.
Snapshots use the canonical material name, because distinct Lua userdata wrappers may refer to one
engine material (the original shapes' model VMTs are shared by engine subrects and the mixer).
Keep the original ITexture reference but rebind its saved name on restore, using the same filename
binding path as scheme painting. The four-state native PoC probe verifies their draws with master
off, in blue, and restored after blue; first-use lazy PBR loading needs settling before capture.
Palette painting deliberately rebinds the texture even when its filename matches. Live RTX probes
rejected a setter-skipping optimization: matching Lua names alone did not establish a drawable
binding. The original R20 binding recipe is retained; palette samples are freshly stamped for QA.
Review follow-up keeps enabled palette changes on R20's paint-only path. Original baselines stay
captured until master off; only that transition restores them by name. This avoids intermediate
natural-texture restores while switching between tinted schemes. Re-enabling after off still
captures another add-on's edits made while disabled. The alias regression also checks this path.
The world mark handler checks shader, texture and current tint. If another
add-on took over just the tint after application, leave its mark alone.
When RTX Remix and Source change places, the game makes every material anew from its file and the painted
values are gone. Nothing here listens for that: the companion writes again what Lua had set
([`_nativeloader_material_writes.lua`](../autorun/_nativeloader_material_writes.lua.md)), the patterns that count
as painted and the drops of `blood_impacts.lua` included. The harness runs both files together.
Off does not unmount packaged materials/PBR or clear existing decals. Impact off/amount zero only
controls extra impacts; master off disables schemes and the mixer too.
