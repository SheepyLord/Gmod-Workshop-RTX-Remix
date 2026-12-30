#include "loudness.h"

#include <algorithm>
#include <cmath>

namespace nl::audio {

float level_of(float distance_multiplier) {
  if (distance_multiplier <= 0) return 0;
  return kReferenceDecibel - 20 * std::log10(distance_multiplier * kReferenceDistance);
}
float multiplier_of(float level) { return level <= 0 ? 0 : std::pow(10.0f, (kReferenceDecibel - level) / 20) / kReferenceDistance; }

float game_gain(float distance_multiplier, float distance) {
  if (distance_multiplier <= 0) return 1;
  // 4 dB more for each 1,200 units, then one over the distance, and near a loud source a curve that bends towards 1.
  const float relative = distance * distance_multiplier * std::pow(10.0f, 4 * (distance / 1200) / 20);
  float gain = relative > 0.1f ? 1 / relative : 10.0f;
  if (gain > 0.5f) {
    const float level = std::floor(level_of(distance_multiplier));
    const float power = level > 90 ? 2.5f - (level - 90) * (2.5f - 0.8f) / 50 : 2.5f;
    const float y = -1 / (std::pow(0.5f, power) * (0.5f - 1));
    gain = 1 - 1 / (y * std::pow(gain, power));
  }
  if (gain < 0.01f) gain = std::max(0.01f * (2 - relative * 0.01f), 0.001f);
  return gain;
}

}  // namespace nl::audio
