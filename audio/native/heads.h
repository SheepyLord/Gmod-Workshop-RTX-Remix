#pragma once
// What a head does to sound from a direction: for each ear a short filter and a delay. Tables measured on real heads (tools/audio/build_heads.py makes
// the file from the SADIE II recordings), on an even grid of directions; between three neighbours of the grid the filters are blended. The filters are
// minimum phase, so blending them does not smear, and the time between the ears is kept apart, so it glides and can be fitted to the listener's head.
#include "vec.h"

#include <cstdint>
#include <memory>
#include <span>
#include <string>
#include <vector>

namespace nl::audio {

constexpr int kTaps = 96;

struct EarFilter {
  alignas(32) float tap[kTaps]{};
  float delay = 0;  // samples later than at the middle of the head (or earlier)
};

// An icosahedron with each edge in twelve: 1,442 directions, five degrees apart.
class Grid {
 public:
  static constexpr int kCuts = 12, kSize = 10 * kCuts * kCuts + 2;
  static const Grid& get();
  V3 direction(int i) const { return points_[static_cast<std::size_t>(i)]; }
  struct Place {
    int point[3];
    float weight[3];
  };
  Place find(V3 direction) const;

 private:
  Grid();
  std::vector<V3> points_;
  std::int16_t index_[20][kCuts + 1][kCuts + 1];
  V3 inverse_[20][3], centre_[20];
};

class Heads {
 public:
  // The file, checked against this program's own grid; null and the reason when it is not usable.
  static std::shared_ptr<const Heads> load(std::span<const std::uint8_t> file, std::string& reason);
  // A plain ball with two ears, reckoned: for tests, and when the file is missing.
  static std::shared_ptr<const Heads> ball();

  int count() const { return static_cast<int>(heads_.size()); }
  const std::string& name(int head) const { return heads_[static_cast<std::size_t>(clamp(head))].name; }
  // `ear`: 0 left, 1 right. `direction` in the head's own frame: x ahead, y left, z up. `size`: of the listener's head to the measured one.
  void ear(int head, int ear, V3 direction, float size, EarFilter& out) const;
  std::size_t bytes() const { return heads_.size() * static_cast<std::size_t>(Grid::kSize) * 2 * (kTaps * sizeof(std::int16_t) + sizeof(float)); }

 private:
  struct Head {
    std::string name;
    float scale = 1;
    std::vector<float> delay;        // [direction * 2 + ear]
    std::vector<std::int16_t> taps;  // [(direction * 2 + ear) * kTaps + tap]
  };
  int clamp(int head) const { return head < 0 || head >= count() ? 0 : head; }
  std::vector<Head> heads_;
};

}  // namespace nl::audio
