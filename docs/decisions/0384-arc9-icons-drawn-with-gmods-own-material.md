# 0384. ARC9's attachment icons drawn with GMod's own material once decoded

- Status: Accepted 2026-12-10, the user's QoL report of the same day (item 8 of the round, "ARC9 UI does not render").
  Amends [ADR 0240](0240-arc9s-attachment-icons-decoded-when-first-drawn.md)'s second point; the rest of it stands.
  Package only: the `load-accelerator` part's add-on (`fs_accel/addon/lua/nlloadaccel/arc9_icons.lua`).
- Report: [qol-2026-12-10-report.md](../handover/qol-2026-12-10-report.md).

## Context

The user's screenshot of ARC9's customization menu in their game: every attachment's icon a white or a black square,
on the slots at the bottom and on the gun. ADR 0240 hands ARC9 a stand-in material for each attachment icon while a map
loads and, the first time the stand-in is drawn or read, decodes the icon with GMod's own `Material` and puts its
texture into the stand-in (`SetTexture("$basetexture", ...)`). Its report measured the load time; the menu itself was
never looked at in a game.

Reproduced in the PoC (x86-64 build) and in a copy of the public build 27128702 (2026-12-10), RTX on, ARC9 and the user's
MP5 loadout: 267 stand-ins in the client, the customization menu's icons white and grey squares. A probe drew one icon
three ways side by side:

- the stand-in after its icon was decoded (`$basetexture` read back as the icon's texture): white;
- GMod's own material for the icon (`Material(path, "mips smooth")`): the icon;
- a fresh `CreateMaterial` made with the icon's texture name: the icon.

`SetTexture` again with `Recompute()`, and the RTX fixes' texture bind cache off (`rtx_texture_bind_cache 0`), changed
nothing: under RTX a material whose `$basetexture` changes after it was first bound keeps drawing its first texture
(`vgui/white`). ADR 0240's tests mocked the material system and could not see it.

## Decision

1. **Once a stand-in's icon is decoded, GMod's own material for the icon is drawn and read in its place.** The draw
   wrappers (`surface.SetMaterial`, `render.SetMaterial`, the material overrides, `MaterialOverrideByIndex`) pass the
   decoded material on instead of the stand-in, and the IMaterial getters (texture, values, size, colour, key values)
   answer from it; `IsError` is true for an icon that failed to decode. The first draw or read still decodes it (ADR
   0240's point 2), so icons nobody opens are still never decoded.
2. The texture still goes into the stand-in, for anything that reaches the stand-in another way (a model's material
   list, a `SetMaterial` on an entity), where it may draw white as before.
3. While no stand-in exists (the switch off, the server realm, `arc9_atts_generate_entities` on), every wrapper is two
   comparisons and the call it wraps; with stand-ins, two table lookups more.

## Consequences

- ARC9's menus show their icons under RTX again; the load-time saving of ADR 0240 is unchanged.
- A Lua that compares the material it gets back with the stand-in (`mat == ATT.Icon`) still matches: ARC9 holds the
  stand-in, and only what is drawn or read changes.
- `nativeloader_load_accel_arc9 0` (from the next map) remains the way back to ARC9's own decoding at load.
