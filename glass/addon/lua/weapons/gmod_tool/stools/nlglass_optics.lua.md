# nlglass_optics.lua

The tool **Glass & Optics**, beside the glass tool.

- **Left click** a thing with a model, or one of our bodies: it becomes the chosen material. Players, NPCs, weapons, parts of the map and glass panes are left alone.
- **Right click**: puts the chosen shape there, standing on the surface and turned to you; counts as a prop. At most five a second for each player.
- **Reload** on a thing: what it was before.

Each has its undo (a look gives back the one before it), and prop protection is asked (`CPPICanTool`, and the game's `CanTool` by the tool gun). While the tool is in the hand the
shape is shown where a right click would put it, made of what is chosen, so its light can be seen before it is there.

Console variables: `nlglass_optics_optic` (look, shape and sizes as one text, [`optics.lua`](../../../nlglass/optics.lua.md)), `nlglass_optics_stands` (which way it stands),
`nlglass_optics_frozen` (it stays where it is put). The page is [`optics_panel.lua`](../../../nlglass/optics_panel.lua.md).
