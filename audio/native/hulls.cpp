#include "hulls.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace nl::audio {
namespace {

// Everything is little-endian and packed as the physics library lays it out: a surface (48 bytes) whose ledge tree (nodes of 28 bytes, the left child
// right behind its parent) leads to ledges (16 bytes), each followed by its triangles (16 bytes: flags and three edges that begin at a point) and
// pointing to its points (16 bytes). Lengths are metres, y down.
constexpr std::uint32_t kMark = 0x59485056;  // VPHY
constexpr std::size_t kSurface = 48, kNode = 28, kLedge = 16, kTriangle = 16, kPoint = 16;

struct Reader {
  std::span<const std::uint8_t> b;
  bool ok = true;
  template <class T>
  T get(std::size_t at) {
    T v{};
    if (at > b.size() || sizeof(T) > b.size() - at) ok = false;
    else std::memcpy(&v, b.data() + at, sizeof(T));
    return v;
  }
};

void ledge(Reader& r, std::size_t at, Hulls& out) {
  const auto points = static_cast<std::int64_t>(at) + r.get<std::int32_t>(at);
  const int count = r.get<std::int16_t>(at + 12);
  if (!r.ok || count < 4 || count > 2048 || points < 0) return;
  std::vector<V3> corner;
  corner.reserve(static_cast<std::size_t>(count) * 3);
  Box box;
  for (int t = 0; t < count; ++t)
    for (int e = 0; e < 3; ++e) {
      const auto index = r.get<std::uint32_t>(at + kLedge + static_cast<std::size_t>(t) * kTriangle + 4 + static_cast<std::size_t>(e) * 4) & 0xffff;
      const auto p = static_cast<std::size_t>(points) + index * kPoint;
      constexpr float unit = 1 / .0254f;
      const V3 v{r.get<float>(p) * unit, r.get<float>(p + 8) * unit, -r.get<float>(p + 4) * unit};
      if (!r.ok || !v.finite() || v.length() > 16384) return;
      corner.push_back(v);
      box.grow(v);
    }
  V3 middle;
  for (const V3& v : corner) middle = middle + v;
  middle = middle * (1 / static_cast<float>(corner.size()));
  struct Side {
    Face face;
    float area;
  };
  std::vector<Side> sides;
  for (std::size_t t = 0; t < corner.size(); t += 3) {
    const V3 cross = (corner[t + 1] - corner[t]).cross(corner[t + 2] - corner[t]);
    const float area = cross.length();
    if (area < 1e-4f) continue;
    V3 n = cross * (1 / area);
    float d = n.dot(corner[t]);
    if (n.dot(middle) > d) n = -n, d = -d;
    const auto same = std::ranges::find_if(sides, [&](const Side& s) { return s.face.n.dot(n) > .9998f && std::abs(s.face.d - d) < .1f; });
    if (same != sides.end()) same->area += area;
    else sides.push_back({{n, d, Matter::generic}, area});
  }
  constexpr std::size_t kMost = 48;
  std::vector<Face> faces;
  if (sides.size() > kMost) {
    // A finely rounded thing: its largest sides and its box are close enough.
    std::ranges::sort(sides, std::greater{}, &Side::area);
    sides.resize(kMost - 6);
    const V3 lo = box.lo, hi = box.hi;
    faces = {{{1, 0, 0}, hi.x, Matter::generic}, {{-1, 0, 0}, -lo.x, Matter::generic}, {{0, 1, 0}, hi.y, Matter::generic},
             {{0, -1, 0}, -lo.y, Matter::generic}, {{0, 0, 1}, hi.z, Matter::generic}, {{0, 0, -1}, -lo.z, Matter::generic}};
  }
  for (const Side& s : sides) faces.push_back(s.face);
  if (faces.size() < 4) return;
  out.bodies.push_back(std::move(faces));
  out.boxes.push_back(box);
}

}  // namespace

Hulls read_hulls(std::span<const std::uint8_t> phy) {
  Hulls out;
  Reader file{phy};
  const auto header = file.get<std::int32_t>(0);
  const auto solids = file.get<std::int32_t>(8);
  if (!file.ok || header < 16 || header > 256 || solids < 1 || solids > 256) return out;
  std::size_t at = static_cast<std::size_t>(header);
  std::span<const std::uint8_t> first;
  for (int i = 0; i < solids; ++i) {
    const auto size = file.get<std::int32_t>(at);
    at += 4;
    if (!file.ok || size <= 0 || at > phy.size() || static_cast<std::size_t>(size) > phy.size() - at) return out;
    if (i == 0) first = phy.subspan(at, static_cast<std::size_t>(size));
    at += static_cast<std::size_t>(size);
  }
  // The text behind the solids: the first "surfaceprop" is the first solid's.
  const std::string_view text(reinterpret_cast<const char*>(phy.data()) + at, phy.size() - at);
  if (const auto key = text.find("\"surfaceprop\""); key != text.npos) {
    const auto open = text.find('"', key + 13);
    const auto close = open == text.npos ? open : text.find('"', open + 1);
    if (close != text.npos && close - open < 128) out.surface = text.substr(open + 1, close - open - 1);
  }
  std::size_t start = 0;
  Reader solid{first};
  if (solid.get<std::uint32_t>(0) == kMark) {
    if (solid.get<std::uint16_t>(6) != 0) return out;  // a tree of another library, a ball
    start = 28;
  }
  if (start + kSurface > first.size()) return out;
  Reader surface{first.subspan(start)};
  const auto root = surface.get<std::int32_t>(32);
  if (root <= 0) return out;
  std::vector<std::size_t> stack{static_cast<std::size_t>(root)};
  for (int steps = 0; !stack.empty() && steps < 4096 && out.bodies.size() < 128; ++steps) {
    const std::size_t node = stack.back();
    stack.pop_back();
    const auto right = surface.get<std::int32_t>(node), own = surface.get<std::int32_t>(node + 4);
    if (!surface.ok) break;
    if (right) {
      const auto other = static_cast<std::int64_t>(node) + right;
      if (other > static_cast<std::int64_t>(node)) stack.push_back(static_cast<std::size_t>(other));
      stack.push_back(node + kNode);
    } else if (own) {
      const auto place = static_cast<std::int64_t>(node) + own;
      if (place >= 0) ledge(surface, static_cast<std::size_t>(place), out);
      surface.ok = true;
    }
  }
  return out;
}

std::shared_ptr<const Bodies> shape_of(const Hulls& hulls, Matter matter) {
  if (matter == Matter::count) matter = matter_of_surface(hulls.surface);
  if (matter == Matter::count) matter = Matter::generic;
  auto shape = std::make_shared<Bodies>();
  for (std::size_t i = 0; i < hulls.bodies.size(); ++i) {
    auto faces = hulls.bodies[i];
    for (Face& f : faces) f.matter = matter;
    shape->add(faces, &hulls.boxes[i]);
  }
  return shape;
}

void axes_of(V3 angles, V3 axis[3]) {
  constexpr float turn = 3.14159265f / 180;
  const float sp = std::sin(angles.x * turn), cp = std::cos(angles.x * turn), sy = std::sin(angles.y * turn), cy = std::cos(angles.y * turn),
              sr = std::sin(angles.z * turn), cr = std::cos(angles.z * turn);
  axis[0] = {cp * cy, cp * sy, -sp};
  axis[1] = {sr * sp * cy - cr * sy, sr * sp * sy + cr * cy, sr * cp};
  axis[2] = {cr * sp * cy + sr * sy, cr * sp * sy - sr * cy, cr * cp};
}

}  // namespace nl::audio
