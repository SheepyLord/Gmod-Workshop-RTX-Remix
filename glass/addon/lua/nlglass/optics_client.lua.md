# optics_client.lua

"Glass & Optics" on a player's computer. `NLGlass.OpticsClient`; its two hooks (`Think`, `PostDrawTranslucentRenderables`) are there only while there is something to draw.

- **Bodies** (`Enter`, `Leave`, from the entity): one mesh for all of the same shape and size, gone with the last of them; a copy of the server's collision that goes
  with the body, for traces. In RTX a body up to 3,000 units behind the eye is drawn as well, for its light may fall before it.
- **Props** (net message `nlglass_optic`: entity number and text; `nlglass_optics`: all of them for whoever joins): the prop is drawn with the slot's material laid
  over the game's glass or metal that the server gave it, by a `RenderOverride` on this computer only. (Garry's Mod ignores a client's `SetMaterial` and
  `SetSubMaterial` on what is the server's.) The package's fixes draw every prop by an override of their own, with the server's material: `RTXCustomDraw` keeps
  them off ours, and what was there before comes back with the prop's old look. If it shows anything else, another tool has painted it since, and that holds.
- **What it costs**: nothing while there is no such thing. Else each body and prop in sight is one draw with its own material, as each pane of the glass tool is; whether
  a look, a prop or a slot has changed is seen ten times a second (`EVERY`), not in every picture.
- **The renderer** (`Tell`): `nlglass.SetOptics` of the [native module](../../../native/README.md) gets all slots in use whenever one changes, after a change of renderer and,
  while the renderer has no picture yet, each second. A slot is drawn with two pictures after it got its look; until then a thing looks as before.
- **Three ways to draw**: the path tracer's with a slot's texture (with an older renderer the glass add-on's own nearest material); Source's with the game's own shader,
  a reflection of the map and the look's colour, in the light of the place (`look.lua`); and plain glass for the moment when one takes over from the other.
- **The preview** (`Ghost`): the tool tells it in every picture. It has the last slot for itself, whose look follows the sliders at once.
