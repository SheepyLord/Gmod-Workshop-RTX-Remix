# 0759. Character sounds follow contact and airway state

31 December 2026 UTC · Proposed · Package only

Extends [0539](0539-imported-characters-are-heard.md), [0613](0613-nonverbal-reactions.md)
and [0690](0690-3d-audio-beside-the-games-mixer.md). The recordings and their licences stay unchanged.

## Contact and drag

Use the same closing speed at the contact point as the landing decision. Reserve
the main transient for a genuine impact. An arm or heel settling and an isolated
brush can sound quietly nearby. Simultaneous secondary limbs have less gain.
Keep the movement notification independent of the sound settings and archives.
The voice shuffle and physical variations each use their own generator. A
rejected or muted request must leave the next gameplay random draw untouched.
Check stock voice eligibility before selecting a take. Failed offers release
reserved social delays.

One moving body can sustain one dominant scrape. Measure tangential velocity
relative to the contact surface, including moving supports. Weight by supported
mass and keep the current surface while loads are close. A lower continuation
threshold carries a slow reversal. A material or clothing change can start the
next take before the old one fades. Apply the listener's volume after the strength
curve so both ends of the slider have an effect. At saturation prefer the
actor the listener is addressing, then nearer drags. Keep other sound families
independent.

## Who heard it

The client's body-bank acknowledgement now carries a two-bit version. If any
listener, including the host, lacks support for the original effect, keep the
game's thuds and scrapes for everyone. An eligible impact group has one ordered
16-bit ID. If Source subsequently plays one of the matching world thuds, offer
its numeric code, mix and position once. A listener without a successful custom
submission can replay that original. A Source event preceding the choice wins.
Keep the original scrape available along with the slide parameters. No file
paths cross the network. The old packet fields stay first.

Creation and binding information protects actor-specific playback from a reused
entity index. Each listener checks the actual files, channel admission, local
mix and active loop. An accepted positional effect means the call reached
Source. Test the finished mix separately.

On water entry, the add-ons use client hooks. When `RTXWater.Sounds.reportsHits`
is set, wait up to 100 ms for `RTXWater_Sounded(ent, kind, x, y, z, now)`.
An admitted splash on that actor cancels the pending body cue. If the body cue
wins, `RTXWater_HitTaken(ent, now)` reports it for 200 ms. Older water builds keep
their former ownership. Leaving a binding cancels its pending tail.

## Voice and breath

Use a checked patch on the secondary voice channel for packaged takes. The
engine already places it at a citizen's head. Adding an eye offset again moved
the source 64 units too high in a measured test. A prone carrier instead
started at the pelvis, so the spatial mixer uses its current mouth offset when
the rig is available. Keep ordinary dialogue and voice chat separate. Leave
distance and wall processing to the mixer.

The existing client watch retires lost channels and expired mouth tracks.
Actual interruptions fade over 70 ms. Keep the selected pitch in both the
mouth envelope and the native chest deadline. A covered airway ends the dry
stroke even if the public state stays the same. Sleep reduces the stroke,
compression softens it, and a terminal command ends active breathing. A real
mechanical expulsion remains distinct from the final staged exhale.

## Evidence

The [body](../../tools/tests/hotloader_body_sound_harness.lua.md),
[voice](../../tools/tests/voice_recovery.lua.md), [bank](../../tools/tests/sounds_harness.lua.md)
and [spatial](../../tools/tests/audio_lua_harness.lua.md) fixtures exercise the
decisions and transport. Mixer recordings remain private. See the
[sound bank](../../packages/sounds/README.md) for the existing inputs.
