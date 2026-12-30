#pragma once
// Rooms made of six slabs, for the tests and the command-line player.
#include "../scene.h"

#include <array>
#include <vector>

namespace nl::audio::rooms {

inline std::vector<Face> slab(V3 lo, V3 hi, Matter m) {
  return {{{1, 0, 0}, hi.x, m}, {{-1, 0, 0}, -lo.x, m}, {{0, 1, 0}, hi.y, m}, {{0, -1, 0}, -lo.y, m}, {{0, 0, 1}, hi.z, m}, {{0, 0, -1}, -lo.z, m}};
}
// Walls 16 units thick around the space from lo to hi.
inline void room(Scene& s, V3 lo, V3 hi, Matter m) {
  constexpr float t = 16;
  const V3 a = lo - V3{t, t, t}, b = hi + V3{t, t, t};
  s.body(slab(a, {lo.x, b.y, b.z}, m));
  s.body(slab({hi.x, a.y, a.z}, b, m));
  s.body(slab(a, {b.x, lo.y, b.z}, m));
  s.body(slab({a.x, hi.y, a.z}, b, m));
  s.body(slab(a, {b.x, b.y, lo.z}, m));
  s.body(slab({a.x, a.y, hi.z}, b, m));
}

}  // namespace nl::audio::rooms
