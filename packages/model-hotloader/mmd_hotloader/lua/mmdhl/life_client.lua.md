# life_client.lua

This screen's half of life and feelings ([life.lua](life.lua.md)): what the server says of a character goes to the Hotloader's natives
(`source/mmdhl/native/life.hpp`), which make breath, blinks, looks, faces, hands and lips of it. The client has no frame hook of its own. The existing hand controllers sample finger motion while a gesture is in progress.

- **Ten times a second** (`MMDHL.LifeWatch`, only while a character's world is here) the networked numbers are compared with what the
  natives were told; only a change costs a call: `SetLife`, `LifeTemper`, `LifeBody`, `LifeMood`, `LifeGaze`, `LifeGazeSelf`.
- **At once:** each event of a `MMDHL.Life` message (`LifeEvent`, `LifeHands`, and the voice).
- **Twice a second:** the settings the natives take for all characters (`LifeSettings`); a server's setting runs no callback on a client.
- **What a tool holds stays:** a posed face keeps the layer's moods out, posed eyes its looks; she still blinks and her lips still speak.
  A character whose bones a tool posed moves nothing by itself.
- **A player's head** goes where the player looks: the layer leaves it alone.
- **Hands** go back to what the character holds after a gesture (`K.GRIPS`), and to a wound, to her own arm, her hair, her cheek, her neck or her heart (`LifeReach`, where the natives have it).
- **An instance that goes on** to somebody else (an NPC's to its corpse) takes its layer with it: only what differs is said.
- **Corpses of this game alone** (their index is below zero; the server cannot speak for them) keep a small mind of their own here for
  their last seconds, from what was known of them, and with the dynamic joints on the muscles for it (`Life.Muscles`, which
  [anatomy.lua](anatomy.lua.md) asks each step).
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

The client refreshes the awake target when entering the unconscious pose. Local corpses use the same breath
drive as networked ones. Automatic pulses skip a held body and expire on their original clock.
When one model replaces another carrier, the mouth and the sound keep separate deadlines. A state change
can stop the voice track even if its sound is muted. A close face held by a tool keeps its original channels.
