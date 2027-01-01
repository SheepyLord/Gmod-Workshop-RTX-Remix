# hotloader_idle_frames_harness.lua

A LuaJIT harness for the Model Hotloader's per-frame work with no character model, and with a few
([ADR 0273](../../docs/decisions/0273-the-hotloaders-frames-cost-nothing-without-a-character.md)), run by
[test_hotloader_idle_frames.py](test_hotloader_idle_frames.py.md).

```powershell
luajit tools\tests\hotloader_idle_frames_harness.lua <scenario> packages\model-hotloader\mmd_hotloader\lua\mmdhl
```

It stubs the parts of Garry's Mod's API the client's `client.lua`, `carrier.lua` and `native_render.lua` use while
they load and while frames run (`hook` with `hook.Run`, `ents.GetAll`, `ents.FindByClass` and `ents.CreateClientside`
counted, `FrameNumber`, `RealTime` and the other clocks on a fake time, convars, `Vector`, `IsValid`, `LocalPlayer`,
`math.Clamp`) and `mmdhl` (the natives' `PrepareFrame` and `PruneRenderCache` counted; `UpdateClientInstances` as
`instances.lua` begins it, a fresh entity list; `HasClientInstances` set by a scenario). Entities are tables whose
`GetNW2String('MMDHLAsset')` is counted: each is one check of whether an entity carries a model. Spawning one runs
`OnEntityCreated`, removing it `EntityRemoved`; a scenario gives one a model with or without the
`EntityNetworkedVarChanged` hook, which runs before the value changes as in the game.

The three files are loaded whole, with GMod's `continue` turned into LuaJIT's `goto` to a label put before the end of
its innermost loop (strings and comments copied as they are). A frame runs `Think` (`MMDHL.NativeVisuals`,
`MMDHL.RenderMode`), `PreRender` (`MMDHL.Shadows`) and the opaque and translucent draw hooks (`MMDHL.PendingVisuals`,
`MMDHL.Models`), at sixty frames a second.

Scenarios: `idle`, `measure` (prints the counts of a frame on a map of 661 candidates with no character model and
with three; it also runs against the files before ADR 0273, which have neither idle helper: give it a folder holding
those three files), `spawn`, `change`, `missed` (prints the frames the turn took), `transmit`, `removed`, `order`,
`preview`, `full_update`, `legacy`, `native_idle`; and in the server realm (`SERVER` true, only `carrier.lua` loaded,
`CreateConVar` and `util.AddNetworkString` stubbed, the natives' `SetMorphs` recorded) `server_pose` and
`server_pose_unannounced`, which run the `MMDHL.NativePose` tick at 66 ticks a second (the table in the test's notes
says what each checks). Prints `PASS <scenario>`; a failed check raises `FAIL <scenario>: <why>` (exit code 1). Writes
no file.

`pose_capture` runs the presentation loop with a moving 56-bone carrier, the
shipped physics LOD and water readers, and a client-only copy with two damaged
bones. It switches paths four times, checks mixed batches, capture refusal,
incomplete palettes and an older module, and counts matrix allocations. A carrier
out of the player's sight takes no pose until the frame in which it is back.
`pose_state` runs the shipped material and morph synchronizers through unchanged
frames, edits, a failed visibility send and both switch positions; it loads `bone_pose.lua`, through which
`instances.lua` applies the PMX bones' manual poses since ADR 0376 (read once per revision).
It also checks a copy of a character with 96 flexes and 120 overflow morphs. Counters
distinguish resolving two methods per pose from reading all 216 live values.

`server_measure` counts asset reads over 1,200 host ticks on a busy map, first without a character and
then with one. `server_carriers` exercises server attachments, same-tick queries, a corpse taking over,
a network change announced before the new value is set, a missed notification and explicit invalidation.

`server_who`, `server_who_handover`, `server_who_listeners`, `server_who_removed` and `server_who_unannounced` run the character hooks of
`carrier.lua` (ADR 0529) in the server realm. The stubbed
`SetNW2...` run the change hook before the value changes, zero timers wait for the scenario, and corpses and active bodies
are bound with the values and in the order `actors.lua` and `active.lua` set them. `beginRemoval` tells of a removal and
leaves the entity valid, as the game does until its tick ends.

`pose_diagnostics` counts the short error checks and diagnostic reports requested by the presentation
loop. It exercises healthy, failed and unavailable probes, plus a genuine presentation error.

`material_slots` polls 69 parts through the shipped visibility and draw code and counts entity
class queries. It covers engine and overflow slots, opaque and hidden parts, an edit and its
network revision, replacement methods, the eight-frame interval and a copy of a player model.

`player_copy` checks that 142 draws of a permanent helper ask for no model paths and pass through
their arguments and results. An ordinary client model becomes a player copy and then turns back.

`shadow_remix`, `shadow_source` and `shadow_unknown` count proxy bounds changes, Source
shadow materials and registrations on the two renderers, with a live toggle or an unavailable switch.

`renderer_change` changes between RTX Remix and Source's shaders three times with a character in view, as the RTX
package does (`NativeLoaderShaderChanged` some frames after the natives know), and writes down every native and shadow
call of a frame: the names registered for each renderer, the shadow taken away again, and RTX frames that make the
calls they made before the first change. Then a change taken back at once, of which only `NativeLoaderRendererChanged`
tells: the shadow of a player who has shadows on under RTX is registered again, with the material of its cut-out part.
The legacy ragdolls' materials are prepared anew after each change.

## Repeated multiplayer ragdolls and NPCs

The `identity` case keeps the existing entity index and fresh generation test
separate from the current model, full key and creation ID checks. It exercises
missing and cleared fields, simultaneous bodies, malformed records, a change
from a prior model, an ordinary replacement and delayed delivery. The
`server_identity` case checks initial publication, changes, cleanup and no
extra sends for unrelated actors, single-player or unchanged bodies.

The same cases exercise both stock NPC classes with a missing asset, rig,
role and count. They check the class tag, late role, held NPC, immediate
dummy, genuine corpse and removal guards. Reusing a former NPC carrier
must reset its controller fields once while retaining the live presentation.
A new NPC says every neutral controller and donor value. A returned NPC
keeps the body it names. A body or corpse says that it is shown. One that
was published while hidden says all of it once, when it is shown.
The client loads the real corpse hook from `actors.lua` to test a delayed
rig, a legacy source and rejection of an inconsistent manifest. A legacy
descriptor with just the wrong asset or just the wrong rig must fail too.
