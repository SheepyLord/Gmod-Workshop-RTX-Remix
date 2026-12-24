# cl_remix_category_0_manager.lua

The 64-bit RTX client loads this library with the other fixes. It connects Source material names
and their texture hashes to Remix categories. Map surfaces, add-ons and the player's overrides
can request categories. Use `rtx_look_hash` to inspect the surface under the crosshair and
`rtx_find_texture_hash` to look up a name. `rtx_set_material_category` changes a mapping.

A material can acquire its first hash after it has been drawn or gain more variants later.
A frame checks up to 64 pending materials, and only while a pass over them is due: after a material
or a hash came or went in the texture tracker (its revision, asked ten times a second), a new request,
a change of the automatic setting or the end of a watch, and every five seconds in any case. Without a
revision a share is checked in every frame. For each hash it remembers the category write
and callback separately. The watch runs for ten seconds after application. Turning automatic
categorization off removes automatic watches. A map change discards the previous queue.

For map chrome that models carry, every entity's model is looked at once a second, a share of them in each frame.

The library calls the client module and the Remix API, registers hooks and console commands,
and prints diagnostics. It has no process exit code. A callback error propagates after the
queue closes any gaps left by expired entries.
