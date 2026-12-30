#pragma once
// The game's sound device: one C++ class in engine.dll that every sound passes on its way out. Found by the name the compiler left in the file (RTTI),
// checked against what this module knows of its functions and of the record of a sound; then a few pointers of its table are exchanged. Nothing of the
// game's code is written, and an engine that does not look as expected is left alone.
//
// Read in the public build 27128702, the dev branch and the x86-64 branch of December 2026: the same in all three.
#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <span>
#include <string>

namespace nl::audio::device {

// The functions of the table that matter here. In a block of up to 1,020 samples the game calls, in this order: mix_begin; for each sound mix_...
// (once for each bus that is open, with the same samples); dsp for the buses, the paint buffer last; transfer.
enum Slot : int {
  kActive = 1, kNothingA = 8, kNothingB = 10, kDsp = 12, kClear = 14, kListener = 15, kMixBegin = 16, kMix8 = 18, kMix8Stereo = 19, kMix16 = 20,
  kMix16Stereo = 21, kNothingC = 22, kTransfer = 23, kRateOut = 28, kSurround = 30, kCentre = 31, kHeadphones = 32, kSlots = 33
};

// The game's record of a sound that plays.
struct Channel {
  std::int32_t id, user;
  void* sound;          // its name and its samples
  void* mixer;
  float volume[12], volume_to[12], volume_by[12];
  std::int32_t ends_at;
  std::int32_t entity, entity_channel, speaker_entity;
  std::int16_t master, base_pitch;
  float pitch;          // 1: as recorded
  std::int32_t groups[8], last_group;
  float loudness;       // what distance, walls, mixer and volume make of it, 0 to 1
  float origin[3], direction[3];
  float distance;       // the multiplier; 0: heard everywhere
  float room_share, facing, far_share, room_least, room_most;
  float radius;
  float wall, wall_to, wall_by;  // the game's own damping by walls, a factor in `loudness`
  std::int16_t zone;
  char kind;            // the first character of the name when it says how the sound is laid out
  char unknown[13];
  std::int32_t special_dsp;
  std::uint8_t flags, more_flags;
  std::uint8_t rest[2];
};
constexpr std::uint8_t kDry = 4, kSpeaker = 8;  // of flags
static_assert(offsetof(Channel, mixer) == 0x10 && offsetof(Channel, entity) == 0xac && offsetof(Channel, pitch) == 0xbc);
static_assert(offsetof(Channel, loudness) == 0xe4 && offsetof(Channel, origin) == 0xe8 && offsetof(Channel, distance) == 0x100);
static_assert(offsetof(Channel, far_share) == 0x10c && offsetof(Channel, radius) == 0x118 && offsetof(Channel, wall) == 0x11c);
static_assert(offsetof(Channel, kind) == 0x12a && offsetof(Channel, special_dsp) == 0x138 && offsetof(Channel, flags) == 0x13c && sizeof(Channel) == 0x140);

struct Pair {
  std::int32_t left, right;
};
using MixFn = void (*)(void* self, Channel* channel, const void* data, int output_offset, int input_offset, int rate, int count, int compress);
using MixBeginFn = void (*)(void* self, int samples);
using DspFn = void (*)(void* self, int preset, Pair* front, Pair* rear, Pair* centre, int samples);
using TransferFn = void (*)(void* self, std::int64_t end);
using ListenerFn = void (*)(void* self, const float* position, const float* forward, const float* right, const float* up);
using ClearFn = void (*)(void* self);
using AskFn = bool (*)(void* self);
// What voice chat, the volume of effects and the fades of the game make of a sound's twelve volumes (0 to 255), for the bus it is given.
using ScaleFn = bool (*)(void* bus, Channel* channel, std::int32_t volume[12], int mixchannels);

struct Device {
  void** table = nullptr;
  ScaleFn scale = nullptr;
};
// Finds and checks all of it in a loaded image; `reason` says what did not fit.
bool find(HMODULE engine, Device& out, std::string& reason);

}  // namespace nl::audio::device
