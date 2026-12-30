#include "heads.h"

#include <cmath>
#include <cstring>
#include <map>

namespace nl::audio {
namespace {

constexpr int kFaces[20][3] = {{0, 11, 5}, {0, 5, 1}, {0, 1, 7}, {0, 7, 10}, {0, 10, 11}, {1, 5, 9}, {5, 11, 4}, {11, 10, 2}, {10, 7, 6}, {7, 1, 8},
                               {3, 9, 4}, {3, 4, 2}, {3, 2, 6}, {3, 6, 8}, {3, 8, 9}, {4, 9, 5}, {2, 4, 11}, {6, 2, 10}, {8, 6, 7}, {9, 8, 1}};
V3 corner(int i) {
  constexpr float g = 1.6180339887f;
  constexpr V3 v[12] = {{-1, g, 0}, {1, g, 0}, {-1, -g, 0}, {1, -g, 0}, {0, -1, g}, {0, 1, g}, {0, -1, -g}, {0, 1, -g}, {g, 0, -1}, {g, 0, 1}, {-g, 0, -1}, {-g, 0, 1}};
  return unit(v[i]);
}

}  // namespace

Grid::Grid() {
  // The points of a face are numbered as they come; one that lies on an edge has its number from the first face that has it. A point is known by the
  // corners it lies between and its shares of them, so no rounding decides.
  std::map<std::uint64_t, int> known;
  for (int f = 0; f < 20; ++f) {
    const V3 a = corner(kFaces[f][0]), b = corner(kFaces[f][1]), c = corner(kFaces[f][2]);
    centre_[f] = unit(a + b + c);
    const float det = a.dot(b.cross(c));
    inverse_[f][0] = b.cross(c) * (1 / det);
    inverse_[f][1] = c.cross(a) * (1 / det);
    inverse_[f][2] = a.cross(b) * (1 / det);
    for (int i = 0; i <= kCuts; ++i)
      for (int j = 0; j <= kCuts; ++j) index_[f][i][j] = -1;
    for (int i = 0; i <= kCuts; ++i)
      for (int j = 0; j <= kCuts - i; ++j) {
        const int share[3] = {i, j, kCuts - i - j};
        std::uint32_t part[3];
        for (int k = 0; k < 3; ++k) part[k] = share[k] ? static_cast<std::uint32_t>((kFaces[f][k] + 1) * 32 + share[k]) : 0;
        std::sort(part, part + 3);
        const auto key = std::uint64_t(part[0]) << 40 | std::uint64_t(part[1]) << 20 | part[2];
        const auto [at, fresh] = known.try_emplace(key, static_cast<int>(points_.size()));
        if (fresh) points_.push_back(unit(a * static_cast<float>(i) + b * static_cast<float>(j) + c * static_cast<float>(share[2])));
        index_[f][i][j] = static_cast<std::int16_t>(at->second);
      }
  }
}
const Grid& Grid::get() {
  static const Grid grid;
  return grid;
}
Grid::Place Grid::find(V3 direction) const {
  const V3 d = unit(direction);
  int face = 0;
  float best = -2;
  for (int f = 0; f < 20; ++f)
    if (const float c = d.dot(centre_[f]); c > best) best = c, face = f;
  float a = std::max(d.dot(inverse_[face][0]), 0.0f), b = std::max(d.dot(inverse_[face][1]), 0.0f), c = std::max(d.dot(inverse_[face][2]), 0.0f);
  const float scale = static_cast<float>(kCuts) / (a + b + c);
  a *= scale, b *= scale, c *= scale;
  int i = std::min(static_cast<int>(a), kCuts), j = std::min(static_cast<int>(b), kCuts - i);
  const int k = std::clamp(static_cast<int>(c), 0, kCuts - i - j);
  const float x = a - static_cast<float>(i), y = b - static_cast<float>(j), z = c - static_cast<float>(k);
  const auto at = [&](int p, int q) { return static_cast<int>(index_[face][p][q]); };
  Place out;
  const int rest = kCuts - i - j - k;
  if (rest <= 0) out = {{at(i, j), at(i, j), at(i, j)}, {1, 0, 0}};
  else if (rest == 1) out = {{at(i + 1, j), at(i, j + 1), at(i, j)}, {x, y, z}};
  else out = {{at(i, j + 1), at(i + 1, j), at(i + 1, j + 1)}, {1 - x, 1 - y, 1 - z}};
  float sum = 0;
  for (float& w : out.weight) w = std::max(w, 0.0f), sum += w;
  for (float& w : out.weight) w /= sum;
  return out;
}

std::shared_ptr<const Heads> Heads::load(std::span<const std::uint8_t> file, std::string& reason) {
  std::size_t at = 0;
  const auto take = [&](void* to, std::size_t n) {
    if (n > file.size() - at) return false;
    std::memcpy(to, file.data() + at, n);
    at += n;
    return true;
  };
  char mark[8]{};
  std::uint32_t head[5]{};  // cuts, directions, taps, heads, rate
  if (!take(mark, 8) || std::memcmp(mark, "NLHEADS1", 8) != 0 || !take(head, sizeof(head))) {
    reason = "not a head table";
    return nullptr;
  }
  if (head[0] != Grid::kCuts || head[1] != Grid::kSize || head[2] != kTaps || head[3] < 1 || head[3] > 16 || head[4] != 44100) {
    reason = "a head table of another version";
    return nullptr;
  }
  const Grid& grid = Grid::get();
  for (int i = 0; i < Grid::kSize; ++i) {
    V3 d;
    if (!take(&d, sizeof(d)) || !(d.dot(grid.direction(i)) > .99999f)) {
      reason = "the head table's directions are not this program's";
      return nullptr;
    }
  }
  auto out = std::make_shared<Heads>();
  for (std::uint32_t h = 0; h < head[3]; ++h) {
    Head one;
    char name[33]{};
    one.delay.resize(Grid::kSize * 2);
    one.taps.resize(static_cast<std::size_t>(Grid::kSize) * 2 * kTaps);
    if (!take(name, 32) || !take(&one.scale, 4) || !take(one.delay.data(), one.delay.size() * 4) || !take(one.taps.data(), one.taps.size() * 2)) {
      reason = "the head table is cut short";
      return nullptr;
    }
    one.name = name;
    for (const float d : one.delay)
      if (!(std::abs(d) < 17) || !(one.scale > 0 && one.scale < 1)) {  // (the widest measured: 15.7; the renderer has room for 17 on a head 1.3 times as large)
        reason = "the head table is damaged";
        return nullptr;
      }
    out->heads_.push_back(std::move(one));
  }
  return out;
}

std::shared_ptr<const Heads> Heads::ball() {
  // Woodworth's way round a ball of 8.75 cm, and a shadow that grows with the frequency: one pole and one zero after Brown and Duda.
  auto out = std::make_shared<Heads>();
  Head one;
  one.name = "ball";
  one.scale = 4.0f / 32768;
  one.delay.resize(Grid::kSize * 2);
  one.taps.resize(static_cast<std::size_t>(Grid::kSize) * 2 * kTaps);
  constexpr float radius = .0875f;
  for (int i = 0; i < Grid::kSize; ++i)
    for (int e = 0; e < 2; ++e) {
      const float cosine = std::clamp(Grid::get().direction(i).y * (e == 0 ? 1.0f : -1.0f), -1.0f, 1.0f), angle = std::acos(cosine);
      const float late = angle < 1.5707963f ? -cosine : angle - 1.5707963f;
      const std::size_t at = static_cast<std::size_t>(i) * 2 + static_cast<std::size_t>(e);
      one.delay[at] = late * radius / kSpeedOfSound * kRate;
      const float alpha = 1.05f + .95f * std::cos(angle * 180 / 150);
      const float beta = 2 * kSpeedOfSound / radius, k = 2 * kRate;
      const float b0 = (alpha * k + beta) / (k + beta), b1 = (beta - alpha * k) / (k + beta), a1 = (beta - k) / (k + beta);
      float x1 = 0, y1 = 0;
      for (int t = 0; t < kTaps; ++t) {
        const float x = t == 0 ? 1.0f : 0.0f, y = b0 * x + b1 * x1 - a1 * y1;
        x1 = x, y1 = y;
        one.taps[at * kTaps + static_cast<std::size_t>(t)] = static_cast<std::int16_t>(std::lround(std::clamp(y / one.scale, -32767.0f, 32767.0f)));
      }
    }
  out->heads_.push_back(std::move(one));
  return out;
}

void Heads::ear(int head, int ear, V3 direction, float size, EarFilter& out) const {
  const Head& h = heads_[static_cast<std::size_t>(clamp(head))];
  const Grid::Place p = Grid::get().find(direction);
  const std::int16_t* row[3];
  float weight[3];
  out.delay = 0;
  for (int k = 0; k < 3; ++k) {
    const std::size_t at = static_cast<std::size_t>(p.point[k]) * 2 + static_cast<std::size_t>(ear);
    row[k] = h.taps.data() + at * kTaps;
    weight[k] = p.weight[k] * h.scale;
    out.delay += p.weight[k] * h.delay[at];
  }
  out.delay *= size;
  for (int t = 0; t < kTaps; ++t)
    out.tap[t] = static_cast<float>(row[0][t]) * weight[0] + static_cast<float>(row[1][t]) * weight[1] + static_cast<float>(row[2][t]) * weight[2];
}

}  // namespace nl::audio
