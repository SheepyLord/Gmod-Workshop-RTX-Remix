#pragma once
// The game's own rule of distance (SDK 2013, public/SoundEmitterSystem and docs of snd_refdb, snd_refdist, snd_gain_max, snd_gain_min,
// snd_foliage_db_loss at their defaults): how loud a sound of a given distance multiplier is at a distance. Used to carry the loudness the game gave a
// sound at one distance over to another one, never to decide it.

namespace nl::audio {

constexpr float kReferenceDecibel = 60, kReferenceDistance = 36;

float level_of(float distance_multiplier);           // the sound level (dB) a multiplier stands for; 0 for a sound without distance
float multiplier_of(float level);                    // and back
float game_gain(float distance_multiplier, float distance);  // 0..1

// The game mixes a sound into two speakers with a power of 0.9 on the average over all directions around the head (1 - (angle / 180)^1.5 to each side).
constexpr float kStereoPower = 0.9f;

}  // namespace nl::audio
