#include "scene.h"

#include <emmintrin.h>

#include <array>
#include <cmath>
#include <limits>
#include <numeric>

namespace nl::audio {
namespace {
constexpr float kFar = 1e30f;

struct Wide {
  __m128 v;
  explicit Wide(V3 p, float w = 0) : v(_mm_setr_ps(p.x, p.y, p.z, w)) {}
};
// Which of `count` bins a place falls into; one that is no number, or beyond all numbers, into the first or the last.
int bin_of(float place, int count) { return place > 0 ? (place < static_cast<float>(count) ? static_cast<int>(place) : count - 1) : 0; }
float area(const Box& b) {
  if (b.empty()) return 0;
  const V3 s = b.hi - b.lo;
  return s.x * s.y + s.y * s.z + s.z * s.x;
}
}  // namespace

// ---- the tree ---------------------------------------------------------------------------------------------------------------------------------------

void Tree::build(std::span<const Box> boxes) {
  nodes_.clear();
  items_.resize(boxes.size());
  std::iota(items_.begin(), items_.end(), 0u);
  if (boxes.empty()) return;
  nodes_.reserve(boxes.size());
  std::vector<V3> centres(boxes.size());
  for (std::size_t i = 0; i < boxes.size(); ++i) centres[i] = (boxes[i].lo + boxes[i].hi) * .5f;

  struct Work {
    std::uint32_t node, first, count;
    int depth;
  };
  std::vector<Work> stack{{0, 0, static_cast<std::uint32_t>(boxes.size()), 0}};
  nodes_.push_back({});
  while (!stack.empty()) {
    const Work w = stack.back();
    stack.pop_back();
    Box all, middle;
    for (std::uint32_t i = 0; i < w.count; ++i) {
      all.grow(boxes[items_[w.first + i]]);
      middle.grow(centres[items_[w.first + i]]);
    }
    Node& node = nodes_[w.node];
    node.lo = all.lo;
    node.hi = all.hi;
    node.at = w.first;
    node.count = w.count;
    if (w.count <= 2 || w.depth >= 60) continue;

    // The cheapest of 15 cuts along each axis, by the surface of what lies on both sides.
    constexpr int kBins = 16;
    float best = area(all) * static_cast<float>(w.count);
    int axis = -1, cut = 0;
    const V3 span = middle.hi - middle.lo;
    for (int a = 0; a < 3; ++a) {
      if (span[a] < 1e-3f) continue;
      std::array<Box, kBins> bin{};
      std::array<std::uint32_t, kBins> held{};
      const float scale = kBins / span[a];
      for (std::uint32_t i = 0; i < w.count; ++i) {
        const auto item = items_[w.first + i];
        const int b = bin_of((centres[item][a] - middle.lo[a]) * scale, kBins);
        bin[static_cast<std::size_t>(b)].grow(boxes[item]);
        ++held[static_cast<std::size_t>(b)];
      }
      std::array<float, kBins> right{};
      Box box;
      std::uint32_t n = 0;
      for (int b = kBins - 1; b > 0; --b) {
        box.grow(bin[static_cast<std::size_t>(b)]);
        n += held[static_cast<std::size_t>(b)];
        right[static_cast<std::size_t>(b)] = area(box) * static_cast<float>(n);
      }
      box = {};
      n = 0;
      for (int b = 0; b + 1 < kBins; ++b) {
        box.grow(bin[static_cast<std::size_t>(b)]);
        n += held[static_cast<std::size_t>(b)];
        if (n == 0 || n == w.count) continue;
        const float cost = area(box) * static_cast<float>(n) + right[static_cast<std::size_t>(b) + 1] + area(all) * .5f;
        if (cost < best) best = cost, axis = a, cut = b + 1;
      }
    }
    std::uint32_t left = 0;
    if (axis >= 0) {
      const float scale = kBins / span[axis];
      auto* const begin = items_.data() + w.first;
      auto* const split = std::partition(begin, begin + w.count, [&](std::uint32_t item) {
        return bin_of((centres[item][axis] - middle.lo[axis]) * scale, kBins) < cut;
      });
      left = static_cast<std::uint32_t>(split - begin);
    } else if (w.count > 8) {
      left = w.count / 2;  // all in one place: in halves, so that no leaf grows long
    }
    if (left == 0 || left == w.count) continue;
    const auto child = static_cast<std::uint32_t>(nodes_.size());
    nodes_[w.node].at = child;
    nodes_[w.node].count = 0;
    nodes_.push_back({});
    nodes_.push_back({});
    stack.push_back({child, w.first, left, w.depth + 1});
    stack.push_back({child + 1, w.first + left, w.count - left, w.depth + 1});
  }
  nodes_.shrink_to_fit();
}

template <class Visit>
void Tree::walk(V3 origin, V3 direction, float reach, Visit&& visit) const {
  if (nodes_.empty()) return;
  const auto turn = [](float d) { return std::abs(d) > 1e-12f ? 1 / d : std::copysign(1e12f, d); };
  const __m128 o = Wide(origin).v, inverse = Wide({turn(direction.x), turn(direction.y), turn(direction.z)}).v;
  // Where the ray enters a box, or kFar.
  const auto enter = [&](const Node& n) {
    const __m128 a = _mm_mul_ps(_mm_sub_ps(_mm_loadu_ps(&n.lo.x), o), inverse);
    const __m128 b = _mm_mul_ps(_mm_sub_ps(_mm_loadu_ps(&n.hi.x), o), inverse);
    const __m128 in = _mm_min_ps(a, b), out = _mm_max_ps(a, b);
    const __m128 from = _mm_max_ss(_mm_max_ss(in, _mm_shuffle_ps(in, in, 1)), _mm_max_ss(_mm_movehl_ps(in, in), _mm_setzero_ps()));
    const __m128 to = _mm_min_ss(_mm_min_ss(out, _mm_shuffle_ps(out, out, 1)), _mm_min_ss(_mm_movehl_ps(out, out), _mm_set_ss(reach)));
    return _mm_comile_ss(from, to) ? _mm_cvtss_f32(from) : kFar;
  };
  struct Later {
    std::uint32_t node;
    float at;
  };
  Later stack[64];
  int depth = 0;
  std::uint32_t current = 0;
  if (enter(nodes_[0]) == kFar) return;
  for (;;) {
    const Node& node = nodes_[current];
    if (node.count) {
      for (std::uint32_t i = 0; i < node.count; ++i)
        if (visit(items_[node.at + i], reach)) return;
    } else {
      const float a = enter(nodes_[node.at]), b = enter(nodes_[node.at + 1]);
      if (a != kFar || b != kFar) {
        const bool first = a <= b;
        if (std::max(a, b) != kFar && depth < 64) stack[depth++] = {node.at + (first ? 1u : 0u), std::max(a, b)};
        current = node.at + (first ? 0u : 1u);
        continue;
      }
    }
    do {
      if (depth == 0) return;
      --depth;
    } while (stack[depth].at > reach);
    current = stack[depth].node;
  }
}

// ---- convex bodies ----------------------------------------------------------------------------------------------------------------------------------

namespace {
// The corners of a body given by its sides: every three sides that meet inside all others. The bodies of a map have few sides; bigger ones bring their
// box with them.
Box corners(std::span<const Face> faces) {
  Box box;
  const std::size_t n = faces.size();
  for (std::size_t i = 0; i < n; ++i)
    for (std::size_t j = i + 1; j < n; ++j)
      for (std::size_t k = j + 1; k < n; ++k) {
        const V3 a = faces[i].n, b = faces[j].n, c = faces[k].n;
        const V3 bc = b.cross(c);
        const float det = a.dot(bc);
        if (std::abs(det) < 1e-4f) continue;
        const V3 p = (bc * faces[i].d + c.cross(a) * faces[j].d + a.cross(b) * faces[k].d) * (1 / det);
        bool in = true;
        for (const Face& f : faces) in = in && f.n.dot(p) <= f.d + .05f;
        if (in) box.grow(p);
      }
  return box;
}
// The box of its six sides along the axes, when it has them (the game's compiler gives them to each brush).
bool axial(std::span<const Face> faces, Box& box) {
  int seen = 0;
  for (const Face& f : faces)
    for (int a = 0; a < 3; ++a) {
      if (std::abs(f.n[a]) < .99999f) continue;
      float* const side = f.n[a] > 0 ? (a == 0 ? &box.hi.x : a == 1 ? &box.hi.y : &box.hi.z) : (a == 0 ? &box.lo.x : a == 1 ? &box.lo.y : &box.lo.z);
      *side = f.n[a] > 0 ? f.d : -f.d;
      seen |= 1 << (a * 2 + (f.n[a] > 0));
    }
  return seen == 63;
}
}  // namespace

bool Bodies::add(std::span<const Face> faces, const Box* bounds) {
  if (faces.size() < 4 || faces.size() > 255) return false;
  Box box;
  if (bounds) box = *bounds;
  else if (!axial(faces, box)) {
    if (faces.size() > 40) return false;
    box = corners(faces);
  }
  const V3 size = box.hi - box.lo;
  if (box.empty() || !size.finite() || std::min({size.x, size.y, size.z}) < 0 || std::max({size.x, size.y, size.z}) < .5f) return false;
  Body body{static_cast<std::uint32_t>(fours_.size()), static_cast<std::uint32_t>(faces_.size()), static_cast<std::uint16_t>((faces.size() + 3) / 4),
            static_cast<std::uint16_t>(faces.size())};
  for (std::size_t i = 0; i < faces.size(); i += 4) {
    Four four;
    for (std::size_t k = 0; k < 4; ++k) {
      const bool has = i + k < faces.size();
      four.x[k] = has ? faces[i + k].n.x : 0;
      four.y[k] = has ? faces[i + k].n.y : 0;
      four.z[k] = has ? faces[i + k].n.z : 0;
      four.d[k] = has ? faces[i + k].d : kFar;
    }
    fours_.push_back(four);
  }
  faces_.insert(faces_.end(), faces.begin(), faces.end());
  bodies_.push_back(body);
  boxes_.push_back(box);
  return true;
}

bool Bodies::cross(int index, V3 origin, V3 direction, float reach, float& from, float& to) const {
  const Body& body = bodies_[static_cast<std::size_t>(index)];
  const __m128 ox = _mm_set1_ps(origin.x), oy = _mm_set1_ps(origin.y), oz = _mm_set1_ps(origin.z);
  const __m128 dx = _mm_set1_ps(direction.x), dy = _mm_set1_ps(direction.y), dz = _mm_set1_ps(direction.z);
  const __m128 zero = _mm_setzero_ps(), least = _mm_set1_ps(1e-7f), under = _mm_set1_ps(-1e-7f), far = _mm_set1_ps(kFar), near = _mm_set1_ps(-kFar);
  __m128 in = near, out = _mm_set1_ps(reach);
  for (int i = 0; i < body.fours; ++i) {
    const Four& f = fours_[body.four + static_cast<std::uint32_t>(i)];
    const __m128 x = _mm_loadu_ps(f.x), y = _mm_loadu_ps(f.y), z = _mm_loadu_ps(f.z);
    const __m128 slope = _mm_add_ps(_mm_add_ps(_mm_mul_ps(x, dx), _mm_mul_ps(y, dy)), _mm_mul_ps(z, dz));
    const __m128 room = _mm_sub_ps(_mm_loadu_ps(f.d), _mm_add_ps(_mm_add_ps(_mm_mul_ps(x, ox), _mm_mul_ps(y, oy)), _mm_mul_ps(z, oz)));
    const __m128 entering = _mm_cmplt_ps(slope, under), leaving = _mm_cmpgt_ps(slope, least);
    // Outside of a side it runs along, or goes away from: it never comes in.
    if (_mm_movemask_ps(_mm_andnot_ps(entering, _mm_cmplt_ps(room, zero)))) return false;
    const __m128 t = _mm_div_ps(room, slope);
    in = _mm_max_ps(in, _mm_or_ps(_mm_and_ps(entering, t), _mm_andnot_ps(entering, near)));
    out = _mm_min_ps(out, _mm_or_ps(_mm_and_ps(leaving, t), _mm_andnot_ps(leaving, far)));
  }
  in = _mm_max_ps(in, _mm_movehl_ps(in, in));
  out = _mm_min_ps(out, _mm_movehl_ps(out, out));
  from = _mm_cvtss_f32(_mm_max_ss(in, _mm_shuffle_ps(in, in, 1)));
  to = _mm_cvtss_f32(_mm_min_ss(out, _mm_shuffle_ps(out, out, 1)));
  return from <= to && to > 0;
}
int Bodies::side(int index, V3 origin, V3 direction, float from) const {
  const Body& body = bodies_[static_cast<std::size_t>(index)];
  int best = -1;
  float nearest = kFar;
  if (from <= 0) return best;
  for (int i = 0; i < body.faces; ++i) {
    const Face& f = faces_[body.face + static_cast<std::uint32_t>(i)];
    const float slope = f.n.dot(direction);
    if (slope >= -1e-7f) continue;
    const float off = std::abs((f.d - f.n.dot(origin)) / slope - from);
    if (off < nearest) nearest = off, best = i;
  }
  return best;
}
const Face& Bodies::face(int body, int side) const {
  const Body& b = bodies_[static_cast<std::size_t>(body)];
  return faces_[b.face + static_cast<std::uint32_t>(std::clamp(side, 0, b.faces - 1))];
}
Matter Bodies::matter(int body) const { return faces_[bodies_[static_cast<std::size_t>(body)].face].matter; }
bool Bodies::contains(int index, V3 p) const {
  const Body& b = bodies_[static_cast<std::size_t>(index)];
  for (int i = 0; i < b.faces; ++i) {
    const Face& f = faces_[b.face + static_cast<std::uint32_t>(i)];
    if (f.n.dot(p) > f.d) return false;
  }
  return true;
}
std::size_t Bodies::bytes() const {
  return fours_.capacity() * sizeof(Four) + faces_.capacity() * sizeof(Face) + bodies_.capacity() * sizeof(Body) + boxes_.capacity() * sizeof(Box);
}

// ---- things that move -------------------------------------------------------------------------------------------------------------------------------

Things::Things(std::vector<Thing> things) : things_(std::move(things)) {
  std::erase_if(things_, [](const Thing& t) { return !t.shape || t.shape->size() == 0; });
  std::vector<Box> boxes;
  boxes.reserve(things_.size());
  for (const Thing& t : things_) {
    Box own, world;
    for (const Box& b : t.shape->boxes()) own.grow(b);
    for (int c = 0; c < 8; ++c) {
      const V3 p{c & 1 ? own.hi.x : own.lo.x, c & 2 ? own.hi.y : own.lo.y, c & 4 ? own.hi.z : own.lo.z};
      world.grow(t.origin + t.axis[0] * p.x + t.axis[1] * p.y + t.axis[2] * p.z);
    }
    boxes.push_back(world);
  }
  tree_.build(boxes);
}

// ---- the scene --------------------------------------------------------------------------------------------------------------------------------------

void Scene::triangle(V3 a, V3 b, V3 c, Matter matter) {
  const V3 ab = b - a, ac = c - a, n = ab.cross(ac);
  if (n.length() < 1e-3f) return;
  triangles_.push_back({a, ab, ac, unit(n), matter});
}
void Scene::finish() {
  std::vector<Box> boxes = bodies_.boxes();
  boxes.reserve(boxes.size() + triangles_.size());
  for (const Triangle& t : triangles_) {
    Box b;
    b.grow(t.a);
    b.grow(t.a + t.ab);
    b.grow(t.a + t.ac);
    b.lo = b.lo - V3{.01f, .01f, .01f};
    b.hi = b.hi + V3{.01f, .01f, .01f};
    boxes.push_back(b);
  }
  bounds_ = {};
  for (const Box& b : boxes) bounds_.grow(b);
  tree_.build(boxes);
}
std::size_t Scene::bytes() const {
  return bodies_.bytes() + triangles_.capacity() * sizeof(Triangle) + (triangles_.size() + static_cast<std::size_t>(bodies_.size())) * 40;
}

// ---- rays -------------------------------------------------------------------------------------------------------------------------------------------

namespace {
bool meets(V3 a, V3 ab, V3 ac, V3 origin, V3 direction, float reach, float& t) {
  const V3 p = direction.cross(ac);
  const float det = ab.dot(p);
  if (std::abs(det) < 1e-8f) return false;
  const float inverse = 1 / det;
  const V3 s = origin - a;
  const float u = s.dot(p) * inverse;
  if (u < 0 || u > 1) return false;
  const V3 q = s.cross(ab);
  const float v = direction.dot(q) * inverse;
  if (v < 0 || u + v > 1) return false;
  t = ac.dot(q) * inverse;
  return t > 0 && t < reach;
}
V3 into(const Thing& t, V3 v) { return {v.dot(t.axis[0]), v.dot(t.axis[1]), v.dot(t.axis[2])}; }
V3 out_of(const Thing& t, V3 v) { return t.axis[0] * v.x + t.axis[1] * v.y + t.axis[2] * v.z; }
bool passes(const Box& b, V3 o, V3 d, float reach) {
  float from = 0, to = reach;
  for (int a = 0; a < 3; ++a) {
    if (std::abs(d[a]) < 1e-12f) {
      if (o[a] < b.lo[a] || o[a] > b.hi[a]) return false;
      continue;
    }
    const float x = (b.lo[a] - o[a]) / d[a], y = (b.hi[a] - o[a]) / d[a];
    from = std::max(from, std::min(x, y));
    to = std::min(to, std::max(x, y));
  }
  return from <= to;
}
}  // namespace

bool World::hit(V3 origin, V3 direction, float reach, Hit& found, unsigned ignore) const {
  constexpr std::uint32_t kNone = ~0u;
  std::uint32_t nearest = kNone, thing_nearest = kNone;
  int part = 0;
  float at = reach;
  const auto bodies = scene_ ? static_cast<std::uint32_t>(scene_->bodies_.size()) : 0u;
  if (scene_)
    scene_->tree_.walk(origin, direction, reach, [&](std::uint32_t item, float& limit) {
      float from, to;
      if (item < bodies) {
        if (!scene_->bodies_.cross(static_cast<int>(item), origin, direction, limit, from, to) || from <= 0) return false;
      } else {
        const auto& t = scene_->triangles_[item - bodies];
        if (!meets(t.a, t.ab, t.ac, origin, direction, limit, from)) return false;
      }
      nearest = item;
      limit = at = from;
      return false;
    });
  if (things_ && !things_->empty())
    things_->tree_.walk(origin, direction, at, [&](std::uint32_t item, float& limit) {
      const Thing& thing = things_->things_[item];
      if (thing.id == ignore && ignore) return false;
      const V3 o = into(thing, origin - thing.origin), d = into(thing, direction);
      for (int i = 0; i < thing.shape->size(); ++i) {
        float from, to;
        if (!passes(thing.shape->box(i), o, d, limit) || !thing.shape->cross(i, o, d, limit, from, to) || from <= 0) continue;
        thing_nearest = item, part = i;
        limit = at = from;
      }
      return false;
    });
  if (thing_nearest != kNone) {
    const Thing& thing = things_->things_[thing_nearest];
    const V3 o = into(thing, origin - thing.origin), d = into(thing, direction);
    const Face& f = thing.shape->face(part, thing.shape->side(part, o, d, at));
    found = {at, out_of(thing, f.n), f.matter, thing.id, true};
    return true;
  }
  if (nearest == kNone) return false;
  if (nearest < bodies) {
    const int body = static_cast<int>(nearest);
    const Face& f = scene_->bodies_.face(body, scene_->bodies_.side(body, origin, direction, at));
    found = {at, f.n, f.matter, 0, true};
  } else {
    const auto& t = scene_->triangles_[nearest - bodies];
    found = {at, t.n.dot(direction) > 0 ? -t.n : t.n, t.matter, 0, false};
  }
  return true;
}

bool World::clear(V3 a, V3 b, unsigned ignore) const {
  const V3 way = b - a;
  const float length = way.length();
  if (length < 1e-3f) return true;
  const V3 direction = way * (1 / length);
  bool blocked = false;
  if (scene_) {
    const auto bodies = static_cast<std::uint32_t>(scene_->bodies_.size());
    scene_->tree_.walk(a, direction, length, [&](std::uint32_t item, float& limit) {
      float from, to;
      if (item < bodies) blocked = scene_->bodies_.cross(static_cast<int>(item), a, direction, limit, from, to) && from > 0;
      else {
        const auto& t = scene_->triangles_[item - bodies];
        blocked = meets(t.a, t.ab, t.ac, a, direction, limit, from);
      }
      return blocked;
    });
  }
  if (!blocked && things_ && !things_->empty()) {
    things_->tree_.walk(a, direction, length, [&](std::uint32_t item, float& limit) {
      const Thing& thing = things_->things_[item];
      if (thing.id == ignore && ignore) return false;
      const V3 o = into(thing, a - thing.origin), d = into(thing, direction);
      for (int i = 0; i < thing.shape->size() && !blocked; ++i) {
        float from, to;
        blocked = passes(thing.shape->box(i), o, d, limit) && thing.shape->cross(i, o, d, limit, from, to) && from > 0;
      }
      return blocked;
    });
  }
  return !blocked;
}

int World::between(V3 a, V3 b, Crossing* out, int most, unsigned ignore) const {
  const V3 way = b - a;
  const float length = way.length();
  if (length < 1e-3f || most <= 0) return 0;
  const V3 direction = way * (1 / length);
  constexpr int kMost = 64;
  Crossing all[kMost];
  int count = 0;
  const auto keep = [&](float from, float to, Matter matter) {
    if (count < kMost && to > from) all[count++] = {std::max(from, 0.0f), std::min(to, length), matter};
  };
  if (scene_) {
    const auto bodies = static_cast<std::uint32_t>(scene_->bodies_.size());
    scene_->tree_.walk(a, direction, length, [&](std::uint32_t item, float& limit) {
      float from, to;
      if (item < bodies) {
        const int i = static_cast<int>(item);
        if (scene_->bodies_.cross(i, a, direction, limit, from, to)) keep(from, to, scene_->bodies_.face(i, scene_->bodies_.side(i, a, direction, from)).matter);
      } else {
        const auto& t = scene_->triangles_[item - bodies];
        if (meets(t.a, t.ab, t.ac, a, direction, limit, from)) keep(from, from + .5f / kMetres, t.matter);
      }
      return count == kMost;
    });
  }
  if (things_ && !things_->empty()) {
    things_->tree_.walk(a, direction, length, [&](std::uint32_t item, float& limit) {
      const Thing& thing = things_->things_[item];
      if (thing.id == ignore && ignore) return false;
      const V3 o = into(thing, a - thing.origin), d = into(thing, direction);
      for (int i = 0; i < thing.shape->size(); ++i) {
        float from, to;
        if (passes(thing.shape->box(i), o, d, limit) && thing.shape->cross(i, o, d, limit, from, to)) keep(from, to, thing.shape->face(i, thing.shape->side(i, o, d, from)).matter);
      }
      return count == kMost;
    });
  }
  std::sort(all, all + count, [](const Crossing& x, const Crossing& y) { return x.from < y.from; });
  int n = 0;
  for (int i = 0; i < count; ++i) {
    // (two bodies in one another, or that touch, are one wall: it is made of what begins it)
    if (n && all[i].from <= out[n - 1].to + .5f) {
      out[n - 1].to = std::max(out[n - 1].to, all[i].to);
      continue;
    }
    if (n == most) break;
    out[n++] = all[i];
  }
  return n;
}

bool World::inside(V3 p) const {
  if (!scene_) return false;
  bool in = false;
  const auto bodies = static_cast<std::uint32_t>(scene_->bodies_.size());
  scene_->tree_.walk(p, {0, 0, 1}, .01f, [&](std::uint32_t item, float&) {
    in = item < bodies && scene_->bodies_.contains(static_cast<int>(item), p);
    return in;
  });
  return in;
}

}  // namespace nl::audio
