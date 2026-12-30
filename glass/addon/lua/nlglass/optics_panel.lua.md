# optics_panel.lua

The page of the tool "Glass & Optics" (`NLGlass.OpticsPanel.Build`). All that is chosen stands in one console variable, `nlglass_optics_optic` (the text of
[`optics.lua`](optics.lua.md)); the page reads and writes that, so presets, the console and the page agree within a tenth of a second.

- **What it is made of**: a swatch for each material (its colour; the coloured bar at its foot is as long as its rainbow is strong), one line about it, and sliders that begin at
  nature's numbers: refraction, rainbow, tint, depth of the colour, roughness, hollow and its walls. What a metal does not have is grey.
- **What shape**: the shape, its sizes, how it stands, whether it stays where it is put, and in words where its light meets (`P.Focus`). Each shape's sizes are remembered until the game ends.
