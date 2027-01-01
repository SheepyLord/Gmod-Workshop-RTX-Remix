# life_client.lua

The first displayed network actor requests tagged events when supported.
Older counters expire immediately. The bounded contact queue holds a newer
one for at most one second, until the same actor's selection arrives.
An accepted rest choice takes precedence over tentative visual stages.

An actor with the same instance can carry its current expression and its sound owner.
Changing the instance or the seed releases the old voice. The listener checks cancellation
on a state change and while a clip is playing. Displaced air follows the chosen clip's pitch.

The low four bits of `Life.AIR` carry chest compression. Bit 4 means the
mouth is covered. The rescue flag in bit 5 affects the menu independently
so the chest can move as the airway clears.

Menu callers capture `Life.Selection(ent).token` and pass that number as
argument four of `Life.Ask`. A changed token cancels the request locally.
The server makes the final decision. The client continues to show the last
accepted selection until the replacement arrives. Its existing observer
reads manual flags and releases incompatible hand and reach cues.
An early contact queued before the first visible instance keeps its
selection token. A superseding choice discards that pending contact.

This screen's half of life and feelings ([life.lua](life.lua.md)): what the server says of a character goes to the Hotloader's natives
(`source/mmdhl/native/life.hpp`), which make breath, blinks, looks, faces, hands and lips of it. The client has no frame hook of its own. The existing hand controllers sample finger motion while a gesture is in progress.

- **Ten times a second** (`MMDHL.LifeWatch`, only while a character's world is here) the networked numbers are compared with what the
  natives were told; only a change costs a call: `SetLife`, `LifeTemper`, `LifeBody`, `LifeMood`, `LifeGaze`, `LifeGazeSelf`.
- **At once:** each event of a `MMDHL.Life` message (`LifeEvent`, `LifeHands`, and the voice).
- **Twice a second:** the settings the natives take for all characters (`LifeSettings`); a server's setting runs no callback on a client.
- **What a tool holds stays:** a posed face keeps the layer's moods out, posed eyes its looks; she still blinks and her lips still speak.
  A posed ragdoll with the eyes reserved and a free face may show [joint strain](life_strain.lua.md)
  through the mood, eyelid and mouth channels. It has no body or gaze channel in this mode.
- **A player's head** goes where the player looks: the layer leaves it alone.
- **Hands** go back to what the character holds after a gesture (`K.GRIPS`), and to a wound, to her own arm, her hair, her cheek, her neck or her heart (`LifeReach`, where the natives have it).
- **An instance that goes on** to somebody else (an NPC's to its corpse) takes its layer with it: only what differs is said.
- **Corpses of this game alone** (their index is below zero; the server cannot speak for them) keep a small mind of their own here for
  their last seconds, from what was known of them, and with the dynamic joints on the muscles for it (`Life.Muscles`, which
  [anatomy.lua](anatomy.lua.md) asks each step).
  Their movement checks the same remaining time and available limbs as the
  server. Each kind of event has its own visual sequence. A release samples
  the observed pose of the local body and leaves its motion to the solver.
- **For the page:** `Life.Ask(ent, what, value)`, `Life.Aimed()` (the character in front of this player, else
  the player's own), `Life.Count()` (how many live
  here and what a frame costs).

Without the natives' layer (an older native build, or a character whose model has no eyes or face to move) everything here rests.

A Face Poser snapshot reserves the facial channels until the player resumes expressions. The body keeps its own breathing and hand animation.

## Finger reactions

For networked ragdolls and local corpses, an event can set one short motion per hand. A direct blow uses
that arm. A torso impact can reach the other hand a little later. Some nerves move only two neighbouring
fingers. A faint or death opens the hand slowly after a last curl. The event seed controls timing, the
leading finger and the smaller second movement. Several shots together share a single motion on each side.

[anatomy.lua](anatomy.lua.md) and [active_hands.lua](active_hands.lua.md) call
`Life.FingerCue(ent, side, active)` for their own hands. `Life.FingerDelta(cue, digit, joint)` returns
a change in degrees, relative to the current target. The gesture ends by itself. On revival the client
restores the usual hand state and releases any remaining motion through the controller. The hands, twitch
and reaction settings still apply. The client ignores a sleeping body's sudden change in speed if it is
being held by the physics gun, and waits for a new rest before looking for another impact.

The existing settings pass also lets the voice controller refresh cooldowns on a local body.
The client refreshes the awake target when entering the unconscious pose. Local corpses use the same breath
drive as networked ones. Automatic pulses skip a held body and expire on their original clock.
When one model replaces another carrier, the mouth and the sound keep separate deadlines. A state change
can stop the voice track even if its sound is muted. A close face held by a tool keeps its original channels.

## Expression controls

On [native interface version 6](../../../source/LIFE.md), the client sends changed Active
Ragdoll face, gaze and timing values to the writer that owns the displayed character. The
client retains the original seven native settings for older modules. No additional per-frame
hook or network message is needed.

The Life page’s **Expression profile** applies to all instances of a model on this computer.
Select the host’s style, dynamic selection or a specific expression. Subtle and Expressive
retain the host’s style at 70% and 130% of the host’s strength. **Model expressions** also
allows independent settings for tears, sweat and blush and lets a player assign approved
mouth shapes. Automatic preserves the measured defaults. Off suppresses just that automatic
effect. Include fitted overlays also permits a model’s larger graphic when it fits this face.
Manual Face Poser weights retain priority in every mode.

- `Life.FaceProfiles()` provides the localized choices. `Life.FaceProfile(entity[, id])`
  reads or changes the local choice. `Life.FaceEditor(entity)` opens the mapping panel.
- `Life.FaceMap(entity, slot, name)` changes a mouth slot by name, or clears that override
  with nil. For `tears`, `sweat` and `blush`, the options are `auto`, `off` and `fitted`.
  The slot `reset` restores automatic mappings and effects.
- The only new file is `data/mmd_hotloader/life_faces.json`. A user action writes it by
  full asset ID. An unsupported version stays untouched. With EEER facial settings enabled,
  the client also reads the local `rpe_transition/model_profiles.json` if present. Only
  exact carrier assignments can provide missing mouth slots. A local choice wins.
  Ambiguous names, duplicate assignments and unsafe travel never write the shared model.
  If the inherited map is incompatible, the local assignments still apply. A failed save
  restores the previous settings and the selected model’s map. A rapid off/on also reconciles
  the previous map during the quarter-second native fade.

Local corpses share the server’s motion and nerve limits, variation settings, seeded death
plan, prioritization of direct contact and prompt release of deliberate movement when
consciousness ends. Holding a body suppresses pending movement and a disabled grip clears
finger cues. Turning off wound guarding cancels an existing reach. An absent voice, missing
bank or failed sound does not start a false cooldown. A queued puff obeys a later opt-out.

Exercise [the client harness](../../../../../tools/tests/hotloader_face_recovery.lua.md)
and the native Life test for geometry, timing, handoff and diagnostic assertions.

The underwater bubble check exercises the engine fallback when RTX Water is absent or declines to draw. When it draws the effect, the fallback remains idle.

A client with older native modules sees a localized notice on the Life and Active pages explaining which facial settings require an update.

The mouth editor distinguishes Automatic, Off and an explicit shape for each slot. Only inherited choices accepted by the native writer carry an EEER label. Reset clears the per-model overrides. Opening a list populates only that list.

## Contact ordering

Apply the reported state, body, mask and awake target before dispatching a contact.
The next complete snapshot resumes normal polling. A new event can supersede an
older transition immediately. An unconfirmed transition expires after one second
so a coalesced update cannot leave the pose stuck. Manual locks take precedence.

A positive-index carrier can receive a contact before its local model is ready.
Keep at most 48 such events across pending entities and at most 24 per actor,
for one second from the first event. Only a valid carrier can enter this queue.
A missing entity is never sought later by index. Recheck the entity's creation,
model, generation, asset, seed and instance as each becomes available. A change
notification on the same instance preserves the deadline. Rebinding, removal,
disabling the layer or a superseding revival discards obsolete events.

Registration hands this small batch to the existing first-snapshot path.
No additional frame hook, timer or network message is needed. A client-only corpse
installs its own state before delivering a gesture or answering movement after rest.

A stage-aware native can retain the normal loss-of-awareness curve on an impact.
The breath value paired with the state in packed B distinguishes this release from
the old awake value of A arriving late after a hard passive threshold.

A local corpse has no server clock. The viewer switch releases the entire layer.
The corpse switch is reconciled on the existing twice-a-second settings comparison.
Both switches return the face and stop the body, breath and sound. A weak table
keeps a body's first appearance and the timeline already in progress. On return
the first appearance still determines its age. Expired movements, the fall and the
last sound do not play again. The table is discarded for a changed asset or on
removal. There is no additional polling or network message.

A failed profile write retains the last accepted style and mouth mapping and returns a save failure reason. Unchanged profile selections skip both disk and native updates.

The expression editor opens beside the selected model, with the general library
temporarily hidden. The profile and three trial buttons stay visible while the
mapping rows scroll. A trial sends the usual authorized request for that actor
only when the character and its original instance and generation still match.
Face Poser and animation retain ownership. The library returns when the editor
closes, including after a reset or a lost target.

A local no-draw effect that outlasts the carrier's presentation grace period can
release the native instance while leaving the entity in the game. Preserve its
existing timeline under the same weak entity key. A new entity or asset starts
with a fresh timeline.

When a saved correction depends on an unavailable opening vowel, its selector
identifies the missing reference. Re-enabling a compatible vowel restores the
mapping. The extra native detail is read only as part of an editor refresh.

The editor caches its current selections on a table. A refresh during
construction and a later selection change therefore follow the same LuaJIT
storage path. An unavailable or nonnumeric native version falls back to the
older feature set.

A registered version query can supply either an integer or its text form.
A missing, failed or invalid query preserves the legacy limp motion in stage
three. Version 4 supports involuntary motion, while 6 adds model profiles.
A client with profiles but no mouth mapper can still select a style. It has
no mapping button. See [decision 0618](../../../../../docs/decisions/0618-native-life-capabilities.md).

A new impulse on a local corpse also upgrades a running automatic motion.
Under contention the client supplies its own aiming target to the same
priority comparison used for server bodies.

When a reduction in the movement or passive limit displaces active
contacts, the controller ranks them using the current aim. A stable
limit causes no extra aim sampling.

The server's `MMDHLLifeAir` update refreshes the breath mask and local voice state
even when both mood numbers stay constant. A conscious swimmer can hold a breath.
Submerged unconscious characters and fully restricted chests lose the ordinary
breath channel until the condition clears.
