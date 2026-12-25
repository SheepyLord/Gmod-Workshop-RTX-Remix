# faceposer.lua

Extends the installed Sandbox Face Poser on both realms. Right-click selects an imported character. When its life layer
is active, the selecting client samples the visible facial morphs once, before group expansion. A predicted click can
supply that sample in multiplayer. In single player the server asks for it after selection. The server holds the
expression on the character while its other movements continue.

The tool uses a single-use ticket, the current entity, rig and generation. The server validates the tool owner,
selection, edit permission, packet size, unique indices and finite weights before storing a maximum of 64 channels.
Only a confirmed selection fills the client's controls and clipboard. The original tool handles the native sliders.
The extra sliders and the server's left-click copy handle overflow morphs by name.

**Reset** gives an editable blank pose. **Resume live expressions** at the top of the panel deselects the face and restores its previous
facial weights so the stock tool cannot overwrite them on the next frame. A model swap drops the old hold.
When the visible-pose API is missing, stored morphs still work. Other entities keep their ordinary tool behavior.

The add-on loads this extension automatically. The Save and Load buttons use named JSON presets in
`data/mmd_hotloader/face_presets`. The extension uses the `mmdhl_face_read` network message only on demand.
It does not run a per-frame hook or have a command-line exit status.

## A snapshot on a moving character

The client keeps the first predicted click. Replays cannot queue another copy of the old sliders while that selection
is pending or held. Confirmation waits for both the tool selection and the server's hold flag. When a ragdoll wakes
or a character changes rigs while selected, the client rebuilds the panel if its Resume button or generation is stale.

A flex scale below one can leave a full blink outside the slider's range. The selected face temporarily uses scale
one. [The client presentation](instances.lua.md) retains the original scale on unrelated controls. The prior weights
and scale are stored on the selected entity in at most three 510-byte networked strings. They change on capture
and release only. The count and character generation prevent late or incomplete records from being applied.

[New bodies](actors.lua.md) inherit the underlying face and the latest unrelated choices. The original actor keeps its
selection during a temporary takeover. The clipboard survives both handoff and release. Resume restores the original
scale and facial weights, and tells the life layer that the player just interacted with the body.

A confirmed snapshot watches only changed stock sliders for 250 milliseconds. The initial commands can
finish several frames apart. If a captured value reverts to the stored pose during that batch, the client can
repair the channel once before the stock tool reads it. Mouse and keyboard edits, other values, changing
targets, a replaced model, Reset and Resume cancel recovery. The lateSliders test also checks that the
temporary callbacks are removed.
