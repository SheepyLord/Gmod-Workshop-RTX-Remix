// A stand-in renderer: d3d9.dll's rtxfluid_* functions, which write down what they are told. NL_FAKE_OLDER has none of them, NL_FAKE_PART not all.
#include "fakes.h"

#include <cstring>

#define EXPORT extern "C" __declspec(dllexport)

namespace {
fake::Calls calls{};
}
EXPORT fake::Calls* nl_calls() { return &calls; }

#ifndef NL_FAKE_OLDER
EXPORT std::uint32_t rtxfluid_GetApiVersion() { return RTXFLUID_API_VERSION; }
EXPORT int rtxfluid_SetSource(std::uint32_t id, const rtxfluid_Source* source) {
  calls.id = id;
  if (!source) return ++calls.ended, calls.answer;
  if (source->structSize != sizeof(rtxfluid_Source)) return RTXFLUID_E_ARGUMENT;
  ++calls.sources;
  calls.source = *source;
  return calls.answer;
}
EXPORT int rtxfluid_Explode(const rtxfluid_Blast* blast) {
  if (!blast || blast->structSize != sizeof(rtxfluid_Blast)) return RTXFLUID_E_ARGUMENT;
  ++calls.blasts;
  calls.blast = *blast;
  return calls.answer;
}
EXPORT int rtxfluid_SetBodies(const rtxfluid_Body* bodies, std::uint32_t count, std::uint32_t size) {
  if (size != sizeof(rtxfluid_Body) || count > RTXFLUID_MAX_BODIES || (count && !bodies)) return RTXFLUID_E_ARGUMENT;
  ++calls.bodies;
  calls.body_count = count;
  if (count) std::memcpy(calls.body, bodies, count * sizeof(*bodies));
  return calls.answer;
}
EXPORT int rtxfluid_SetSprites(const std::uint64_t* hashes, std::uint32_t count) {
  if (count > RTXFLUID_MAX_SPRITES || (count && !hashes)) return RTXFLUID_E_ARGUMENT;
  ++calls.sprites;
  calls.sprite_count = count;
  if (count) std::memcpy(calls.sprite, hashes, count * sizeof(*hashes));
  return calls.answer;
}
EXPORT int rtxfluid_GetSourceState(std::uint32_t id) { return id == calls.id ? RTXFLUID_STATE_SIMULATED : RTXFLUID_STATE_NONE; }
#ifndef NL_FAKE_PART
EXPORT int rtxfluid_Clear() { return ++calls.clears, RTXFLUID_OK; }
EXPORT int rtxfluid_SetTimeScale(float) { return RTXFLUID_OK; }
EXPORT int rtxfluid_GetStats(rtxfluid_Stats* stats) {
  if (!stats || stats->structSize != sizeof(rtxfluid_Stats)) return RTXFLUID_E_ARGUMENT;
  stats->running = 1;
  stats->volumes = 2;
  stats->cells = 1048576;
  stats->sources = 3;
  stats->lights = 4;
  stats->hiddenSprites = 5;
  stats->lowered = 1;
  stats->memoryBytes = 300ull << 20;
  stats->gpuMilliseconds = 1.5f;
  stats->matter = 0;
  const unsigned nan = 0x7fc00000u;  // (nothing that is no number reaches Lua)
  std::memcpy(&stats->matter, &nan, sizeof(nan));
  stats->refused = 6;
  return RTXFLUID_OK;
}
#endif
#endif
