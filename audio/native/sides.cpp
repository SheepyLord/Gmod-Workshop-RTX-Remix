// The twenty directions of indirect sound: the corners of a dodecahedron would do, but its faces have five corners. These are the points of a spiral,
// moved apart until they lie evenly, with the triangles between them.
#include "answers.h"

#include <cmath>
#include <vector>

namespace nl::audio {
namespace {

struct Spread {
  std::array<V3, kSides> point;
  struct Triangle {
    int corner[3];
    V3 inverse[3];
  };
  std::vector<Triangle> triangles;

  Spread() {
    for (int i = 0; i < kSides; ++i) {
      const float z = 1 - (2 * static_cast<float>(i) + 1) / kSides, r = std::sqrt(1 - z * z), a = static_cast<float>(i) * 2.39996323f;
      point[static_cast<std::size_t>(i)] = {r * std::cos(a), r * std::sin(a), z};
    }
    for (int round = 0; round < 400; ++round) {
      auto next = point;
      for (std::size_t i = 0; i < kSides; ++i) {
        V3 push;
        for (std::size_t j = 0; j < kSides; ++j)
          if (i != j) {
            const V3 away = point[i] - point[j];
            const float d = std::max(away.length(), .01f);
            push = push + away * (1 / (d * d * d));
          }
        next[i] = unit(point[i] + push * .01f);
      }
      point = next;
    }
    // Three points span a triangle of the hull when no other lies beyond their plane.
    for (int a = 0; a < kSides; ++a)
      for (int b = a + 1; b < kSides; ++b)
        for (int c = b + 1; c < kSides; ++c) {
          const V3 p = at(a), q = at(b), r = at(c);
          V3 n = (q - p).cross(r - p);
          if (n.length() < 1e-5f) continue;
          n = unit(n);
          if (n.dot(p) < 0) n = -n;
          bool outer = true;
          for (int o = 0; o < kSides && outer; ++o) outer = o == a || o == b || o == c || n.dot(at(o)) < n.dot(p) + 1e-5f;
          if (!outer) continue;
          const float det = p.dot(q.cross(r));
          if (std::abs(det) < 1e-5f) continue;
          triangles.push_back({{a, b, c}, {q.cross(r) * (1 / det), r.cross(p) * (1 / det), p.cross(q) * (1 / det)}});
        }
  }
  V3 at(int i) const { return point[static_cast<std::size_t>(i)]; }
};
const Spread& spread() {
  static const Spread it;
  return it;
}

}  // namespace

V3 side_direction(int side) { return spread().at(side); }

Pan pan_to_sides(V3 direction) {
  const V3 d = unit(direction);
  Pan best;
  float most = -1e9f;
  for (const auto& t : spread().triangles) {
    const float a = d.dot(t.inverse[0]), b = d.dot(t.inverse[1]), c = d.dot(t.inverse[2]);
    const float least = std::min({a, b, c});
    if (least <= most) continue;
    most = least;
    const float x = std::max(a, 0.0f), y = std::max(b, 0.0f), z = std::max(c, 0.0f), power = std::sqrt(x * x + y * y + z * z);
    if (power < 1e-6f) continue;
    best = {{t.corner[0], t.corner[1], t.corner[2]}, {x / power, y / power, z / power}};
    if (least >= 0) break;
  }
  return best;
}

}  // namespace nl::audio
