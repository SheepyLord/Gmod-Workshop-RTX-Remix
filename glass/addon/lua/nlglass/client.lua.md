# client.lua

Panes on the client: takes the server's records and hits, replays the same fracture, keeps each pane's meshes and matching
collision, and draws them. Broken pieces go to `NLGlassDebris` (its public API only), pictures are [`look.lua`](look.lua.md)'s,
sounds [`sounds.lua`](sounds.lua.md)'s.

- **Messages.** A hit names the pane's revision: stale or repeated ones are ignored, a gap asks for that one pane again
  (`nlglass_sync`, at most every two seconds). One full request when the client is ready. A hit that makes the first hole carries
  the state before it, so nobody needs to have seen the pane. What a window of the engine's leaves in its frame is drawn here from the
  hit on and gets its entity a moment later (`nlglass_take`).
- **Building.** The frame of a break builds what is left of the glass and the edge of the hole; its cracks follow one frame
  later and its collision in a frame of its own. Hits that only crack wait for the next frame. A pane has one place in the queue, whatever hits it;
  at most two panes or one millisecond a frame. A pane full of cracks works out its network in one frame and draws it in the
  next. The glass is built again only when a piece is gone or a bullet made a hole.
- **Late falls.** The server names a shard that hung by a thread; the client releases the same one (`nlglass_fall`).
- **Creep.** A pane that took more than half of what it holds creaks once more a little later, and its cracks run on.
- **Weather** (`rtx_glass_rain`; 0 asks nothing and builds dry panes). Once a second the client compares `nativeloader_weather` with what its panes show; when rain begins or ends
  the panes are built again, two a frame.
- **Prediction.** An identical frozen copy of what remains lets the player's movement and traces meet the glass that is left.
  The engine takes a tenth of a millisecond for each of its polygons: until they are made nothing is in the way, and where
  nobody else plays, so that no movement is predicted, they wait for half a second of peace. Where others play, what a player's hull
  will take out of a frame stands in nobody's predicted way (`SetupMove`). Windows the engine owns keep the engine's collision and picture; only their cracks are drawn.
- **Drawing.** A dense array of records, plain arithmetic against the view, and state calls only where a pane needs another
  value. A pane that stands still costs its pose test, a matrix and one draw; rims, cracks and hearts up to 1,600 units.
  Cracks are built for the face somebody looks at; the other face follows when it is first seen, and both stay.

`Observe` (a function set from Lua) reports receipt, built hole and draws for tests. Hooks: `Think`,
`PostDrawTranslucentRenderables`, entity creation and removal, cleanup and shutdown, which free everything. No files.

All of a pane of tempered glass comes down (ADR 0568): `NLGlassDebris.Sheet` takes it, no piece of it is worked out here, and the clear pane is drawn for two more
pictures, until the native world's web of cracks is there.
