#pragma once
// The end of every sound in a room: sixteen delays that feed one another (Jot's network), losing in each round what the room's decay asks for in each
// band. Its power is known, so it can be asked for a given amount of it; where it comes from is given by the twenty sides.
#include "answers.h"

#include <cstdint>
#include <vector>

namespace nl::audio {

class Tail {
 public:
  Tail();
  void reset();
  // For the next block: the decay, and the share of each side (powers, sum 1).
  void aim(const Bands& decay, const std::array<float, kSides>& side);
  // What to multiply a sound's bands with, so that the tail it leaves has the sound's own energy.
  Bands level() const { return level_; }
  // Adds to twenty signals of n samples.
  void run(const float* in, int n, float* const* sides);
  bool silent() const { return static_cast<float>(quiet_) > (longest_ * 1.1f + .2f) * kRate; }

 private:
  static constexpr int kLines = 16, kReach = 4096;
  struct Pass {
    std::vector<float> line;
    int at = 0;
  };
  std::vector<float> line_[kLines];
  int at_[kLines]{};
  Pass pass_[4];
  alignas(16) float low_[kLines]{}, high_[kLines]{};
  alignas(16) float gain_[kBands][kLines]{}, to_[kBands][kLines]{};
  std::array<float, kSides> side_{}, side_to_{};
  Bands level_;
  bool fresh_ = true;
  float longest_ = 0;  // seconds
  int quiet_ = 1 << 24;
};

}  // namespace nl::audio
