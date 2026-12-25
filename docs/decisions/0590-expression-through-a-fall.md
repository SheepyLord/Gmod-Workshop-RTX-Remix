# 0590. One expression through a fall

Accepted for the local Alive 6 trial on 25 December 2026. Package only.

## Why

A hit could arrive while the NPC was being replaced. The new body had no impact to play, the server sent
zero effort once the fall started, and the client shortened every breath as soon as the character began
to fade. A long interval of awareness could look like a resting face.

## Decision

The [mind](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_model.lua.md) carries the slower
response across a change of body. Its sources are the injury, the effort of moving, the person in view
and the time remaining in the stage. A new carrier can start in the middle of a reaction. Reading the
state consumes no random numbers and changes no deadlines. Lying down alone cannot create an injury.

The two packed integers retain their layout. The client starts its first breath after reading the
incoming moods. Fast intakes and occasional catches give way to smaller, less frequent breaths. A
glance at a visitor eases the squint. An effort to move tightens it. A free, conscious character
resting face down can turn once toward the nearer cheek using the existing neck and torso joints.

Some imported characters have a pair of authored mouth shapes for pain. They must be lip-panel vertex
morphs, move the same area as the vowels and stay within the measured range. Otherwise the native
layer uses the model's own vowels, lid closure and brow travel. Opening shapes share one limit and
update together even at a distance. A posed face retains control. The [snapshot](0586-live-face-snapshots.md)
includes the new keys when present.

The [voice](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_voice.lua.md) asks for the
duration of each active stroke independently of the pause that follows. Older clients keep the original
four return values. The same speaker continues across a handoff. A change of state ends any incompatible
voice and lip track, even at zero volume. The last exhale and air displaced by contact remain separate.

## Consequences

The existing breath, voice, facial and motion controls remain separate. Idle breathing keeps its previous
scale. This uses the existing recordings. A test that observes a playback request cannot assess the mix
at a player's actual listening volume.
