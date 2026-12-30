#include "blood_mesh.h"

#include <emmintrin.h>

#include <algorithm>
#include <cstddef>

namespace nl::fluid::blood {
namespace {

struct Detail {
  unsigned round, cap, between;  // corners of a ring; rings of a round end besides its tip; rings between a middle and a neck
};
// By a radius in pixels: the corners of an outline stay within half a pixel of its circle.
Detail detail(float pixels) {
  if (pixels < .9f) return {5, 0, 0};  // a double pyramid: less than two pixels wide
  if (pixels < 2.2f) return {6, 1, 0};
  if (pixels < 5) return {8, 1, 1};
  if (pixels < 8) return {10, 2, 1};
  if (pixels < 13) return {12, 2, 1};
  if (pixels < 28) return {16, 3, 2};
  return {24, 4, 3};
}
constexpr float kLeast = .5f;   // pixels: what is thinner is drawn this thick, up to
constexpr float kFatter = 2.6f; // so many times its size; else it would flicker
constexpr unsigned kDomes[4] = {8, 12, 22, 40};

unsigned dome_detail(float pixels) { return pixels < 3 ? 0 : pixels < 8 ? 1 : pixels < 20 ? 2 : 3; }

__m128 load(Vec v) { return _mm_setr_ps(v.x, v.y, v.z, 0); }

}  // namespace

// Where the rings are: of a round end at equal angles; between a middle and a neck where the drop's outline bends, as shares of its reach.
Surface::Surface() : work_(std::make_unique<Work>()) {
  for (unsigned n = 1; n < caps_.size(); ++n)
    for (unsigned k = 0; k < n; ++k) caps_[n][k] = std::sin(static_cast<float>(k + 1) / static_cast<float>(n + 1) * kPi * .5f);
  between_ = {{{}, {.62f}, {.46f, .9f}, {.34f, .64f, .95f}}};
  for (unsigned n = 3; n < circle_.size(); ++n) {
    const float one = 2 * kPi / static_cast<float>(n);
    for (unsigned k = 0; k < n; ++k) circle_[n][k] = {std::cos(one * static_cast<float>(k)), std::sin(one * static_cast<float>(k))};
    fat_[n] = 1 / std::sqrt(std::sin(one) / one);
  }
}

void Surface::need(Mesh& out, unsigned corners, unsigned faces) {
  if (out.corners.size() < out.corner_count + corners) out.corners.resize(std::max<std::size_t>(out.corner_count + corners, out.corners.size() * 2));
  if (out.faces.size() < out.face_count + faces) out.faces.resize(std::max<std::size_t>(out.face_count + faces, out.faces.size() * 2));
}

void Surface::begin(Mesh& out, unsigned colour) {
  out.parts[out.part_count] = {static_cast<std::uint8_t>(colour), out.face_count, 0, out.corner_count, 0};
}
void Surface::close(Mesh& out) {
  auto& part = out.parts[out.part_count];
  part.count = out.face_count - part.first;
  part.corners = out.corner_count - part.first_corner;
  if (!part.count) return;
  ++out.part_count;
  if (part.first_corner)
    for (unsigned k = part.first; k < out.face_count; ++k) out.faces[k] -= part.first_corner;
}

// What each drop looks like now: a middle, and two halves that end in a neck or in a tip. Its volume decides how thick it is.
void Surface::shapes(const Blood& blood, const Look& look) {
  auto& w = *work_;
  const unsigned n = blood.count();
  const float owed = blood.owed();
  for (unsigned i = 0; i < n; ++i) w.at[i] = blood.place(i) + blood.moves(i) * owed;
  for (unsigned i = 0; i < n; ++i) {
    const int a = blood.before(i), b = blood.next(i);
    w.along[i] = a < 0 && b < 0 ? blood.lies(i) : (w.at[b < 0 ? i : static_cast<unsigned>(b)] - w.at[a < 0 ? i : static_cast<unsigned>(a)]).unit(blood.lies(i));
    w.length[i] = b < 0 ? 0 : (w.at[static_cast<unsigned>(b)] - w.at[i]).length();
  }
  for (unsigned i = 0; i < n; ++i) {
    const int a = blood.before(i), b = blood.next(i);
    const float r = blood.size(i), away = (w.at[i] - look.eye).length(), one = look.pixels / std::max(away, 1.f);
    // Too thin for a pixel it would flicker; right before the eye it would fill the picture.
    const float thin = std::clamp(kLeast / std::max(r * one, 1e-4f), 1.f, kFatter), near = std::clamp((away - 3) * .15f, 0.f, 1.f);
    w.grow[i] = thin * near * blood.fades(i);
    float lengths = 0;
    for (unsigned s = 0; s < 2; ++s)
      lengths += (s ? b : a) >= 0 ? w.length[s ? i : static_cast<unsigned>(a)] * .5f : r * (1 + blood.stretch(i, s)) * (4.0f / 3 - blood.tip(i, s) * (1.0f / 3));
    w.even[i] = std::min(std::sqrt(blood.amount(i) / (kPi * lengths)), r * 1.1f);
  }
  for (unsigned i = 0; i < n; ++i) {
    auto& shape = w.now[i];
    const float r = blood.size(i), grow = w.grow[i];
    const Vec at = w.at[i], to = w.along[i];
    shape.at = at;
    float left = blood.amount(i) * (1 / kPi), share = 0;  // what of its volume is not in the necks; and what the square of its radius is multiplied by
    for (unsigned s = 0; s < 2; ++s) {
      auto& half = shape.half[s];
      const int k = s ? blood.next(i) : blood.before(i);
      const float sign = s ? 1.f : -1.f;
      if (k < 0) {
        const float h = r * (1 + blood.stretch(i, s)), tip = blood.tip(i, s);
        const Vec way = to * (sign * h * grow);
        half = {at + way, way, way, 0, tip, 1};
        share += h * (2.0f / 3 - tip * (1.0f / 6));
        continue;
      }
      // A smooth curve through the drops of the thread; each has it up to the middle between two.
      const unsigned o = static_cast<unsigned>(k), front = s ? i : o;
      const float l = w.length[front];
      const Vec mine = to * l, other = w.along[o] * l, whole = w.at[o] - at;
      half.end = (at + w.at[o]) * .5f + (mine - other) * (sign * .125f);
      half.leave = mine * (sign * .5f);
      half.arrive = whole * .75f - (mine + other) * (sign * .125f);
      const float neck = std::min(w.even[i], w.even[o]) * (1 - blood.necks(front)), reach = gathers(blood.necks(front), l * .5f, r);
      half.neck = neck * .5f * (grow + w.grow[o]);
      half.point = 1;
      half.reach = l > 1e-6f ? reach / (l * .5f) : 1;
      left -= (l * .5f - reach * .5f) * neck * neck;
      share += reach * .5f;
    }
    shape.radius = std::clamp(std::sqrt(std::max(0.f, left / std::max(share, 1e-6f))), r * .3f, r * 1.15f) * grow;
    if (blood.before(i) < 0 && blood.next(i) < 0) {
      // Few rings cut its round ends short: it is drawn so much larger that its volume is right.
      static constexpr float kCut[5] = {1.26f, 1.055f, 1.024f, 1.013f, 1.008f};
      const float larger = kCut[detail(r * grow * look.pixels / std::max(1.f, (at - look.eye).length())).cap];
      shape.radius = std::sqrt(std::max(0.f, left / std::max(share, 1e-6f))) * grow * larger;
      for (auto& half : shape.half) half.leave = half.arrive = half.leave * larger, half.end = at + half.leave;
    }
    w.pixels[i] = shape.radius * look.pixels / std::max(1.f, (at - look.eye).length());
  }
}

// How many rings the thread that begins with this drop has, and how thick it is on the screen.
unsigned Surface::rings(const Blood& blood, unsigned head, float finer, float& thick) const {
  unsigned drops = 0;
  thick = 0;
  for (int i = static_cast<int>(head); i >= 0; i = blood.next(static_cast<unsigned>(i))) ++drops, thick = std::max(thick, work_->pixels[static_cast<unsigned>(i)]);
  thick *= finer;
  const auto d = detail(thick);
  return drops + 2 * d.cap + (drops - 1) * (2 * d.between + 1);
}

void Surface::join(unsigned from, unsigned to, unsigned round, Mesh& out) {
  auto* f = out.faces.data() + out.face_count;
  for (unsigned k = 0; k < round; ++k) {
    const unsigned next = k + 1 == round ? 0 : k + 1;
    f[0] = from + k, f[1] = to + next, f[2] = from + next;
    f[3] = from + k, f[4] = to + k, f[5] = to + next;
    f += 6;
  }
  out.face_count += round * 6;
}

namespace {

// A half's place and direction at u, 0 at its middle and 1 at its end.
void bend(const Shape& s, const Half& h, float u, Vec& at, Vec& way) {
  const float u2 = u * u, u3 = u2 * u;
  at = s.at * (2 * u3 - 3 * u2 + 1) + h.leave * (u3 - 2 * u2 + u) + h.end * (3 * u2 - 2 * u3) + h.arrive * (u3 - u2);
  way = (s.at - h.end) * (6 * u2 - 6 * u) + h.leave * (3 * u2 - 4 * u + 1) + h.arrive * (3 * u2 - 2 * u);
}
// The same place of the liquid in another picture: a drop's stays in the drop, a filament's in the filament. So also across a tear.
float same(float u, float reach, float other) { return u <= reach ? u * (other / reach) : other + (u - reach) / std::max(1 - reach, 1e-4f) * (1 - other); }

}  // namespace

void Surface::pole(const Shape& now, const Shape& before, unsigned side, Mesh& out) {
  auto& c = out.corners[out.corner_count++];
  const Vec p = now.half[side].end, n = now.half[side].arrive.unit();
  Vec o, way;
  bend(before, before.half[side], before.half[side].reach, o, way);
  c.position[0] = p.x, c.position[1] = p.y, c.position[2] = p.z;
  c.normal[0] = n.x, c.normal[1] = n.y, c.normal[2] = n.z;
  c.texcoord[0] = c.texcoord[1] = .5f;
  c.color = 0xffffffff;
  c.before[0] = o.x, c.before[1] = o.y, c.before[2] = o.z;
  c.last = 0;
}

// sign: 1 where the half goes the way of the thread, from its front to its back, and -1 where it goes against it.
void Surface::ring(const Shape& now, const Shape& before, unsigned side, float u, float sign, unsigned round, Frame& frame, Mesh& out) {
  const auto curve = [&](const Shape& s, float at, Vec& middle, Vec& way, float& radius, float& slope) {
    const Half& h = s.half[side];
    bend(s, h, at, middle, way);
    // The square of its radius: of a round end 1 - u^2, else a smooth step from the drop down to the neck.
    const float x = std::min(1.f, at / h.reach), length = way.length(), wide = s.radius * s.radius, neck = h.neck * h.neck, tear = h.point, even = 1 - tear;
    const float square = even * wide * (1 - at * at) + tear * (neck + (wide - neck) * (1 - x * x * (3 - 2 * x)));
    const float d = even * wide * (-2 * at) + tear * (wide - neck) * (6 * x * (x - 1)) / h.reach;
    radius = std::sqrt(std::max(square, 1e-8f));
    way = length > 1e-6f ? way * (sign / length) : (side ? h.end - s.at : s.at - h.end).unit();
    slope = std::clamp(d / (2 * radius * std::max(length, 1e-4f)), -24.f, 24.f) * sign;
  };
  Vec c, t, c0, t0;
  float r, slope, r0, slope0;
  curve(now, u, c, t, r, slope);
  curve(before, same(u, now.half[side].reach, before.half[side].reach), c0, t0, r0, slope0);
  // The direction that the corners are counted from goes along with the thread and does not twist; both pictures count from the same one.
  if (!frame.set) {
    Vec b;
    across(t, frame.now, b);
    frame.before = frame.now;
    frame.set = true;
  }
  const auto carry = [](Vec& n, Vec along) {
    Vec m = n - along * n.dot(along);
    if (m.dot(m) < 1e-4f) {
      Vec b;
      across(along, m, b);
    }
    n = m.unit();
  };
  carry(frame.now, t);
  carry(frame.before, t0);
  const Vec n = frame.now, b = t.cross(n), n0 = frame.before, b0 = t0.cross(n0);
  const float fat = fat_[round], upright = 1 / std::sqrt(1 + slope * slope);
  const __m128 middle = load(c), middle0 = load(c0), pn = load(n * (r * fat)), pb = load(b * (r * fat)), on = load(n0 * (r0 * fat)), ob = load(b0 * (r0 * fat));
  const __m128 nn = load(n * upright), nb = load(b * upright), nt = load(t * (-slope * upright));
  auto* k = reinterpret_cast<float*>(out.corners.data() + out.corner_count);
  const __m128 rest = _mm_castsi128_ps(_mm_setr_epi32(0x3f000000, 0x3f000000, -1, 0));  // .5, .5, white
  for (unsigned i = 0; i < round; ++i, k += 16) {
    const __m128 x = _mm_set1_ps(circle_[round][i][0]), y = _mm_set1_ps(circle_[round][i][1]);
    // Each store reaches into the next field, which is written after it.
    _mm_storeu_ps(k, _mm_add_ps(middle, _mm_add_ps(_mm_mul_ps(pn, x), _mm_mul_ps(pb, y))));
    _mm_storeu_ps(k + 3, _mm_add_ps(nt, _mm_add_ps(_mm_mul_ps(nn, x), _mm_mul_ps(nb, y))));
    _mm_storeu_ps(k + 6, rest);
    _mm_storeu_ps(k + 12, _mm_add_ps(middle0, _mm_add_ps(_mm_mul_ps(on, x), _mm_mul_ps(ob, y))));
  }
  out.corner_count += round;
}

void Surface::thread(Blood& blood, unsigned head, float finer, Mesh& out) {
  auto& w = *work_;
  float thick = 0;
  const unsigned all = rings(blood, head, finer, thick);
  const auto d = detail(thick);
  need(out, all * d.round + 2, all * d.round * 6);
  Frame frame;
  const auto old = [&](unsigned i) -> const Shape& { return blood.seen(i); };
  unsigned tip = out.corner_count;
  pole(w.now[head], old(head), 0, out);
  unsigned last = out.corner_count;
  bool first = true;
  const auto put = [&](unsigned i, unsigned side, float at, float sign) {
    const unsigned here = out.corner_count;
    ring(w.now[i], old(i), side, at, sign, d.round, frame, out);
    if (first) {
      auto* f = out.faces.data() + out.face_count;
      for (unsigned k = 0; k < d.round; ++k, f += 3) f[0] = tip, f[1] = here + k, f[2] = here + (k + 1 == d.round ? 0 : k + 1);
      out.face_count += d.round * 3;
      first = false;
    } else {
      join(last, here, d.round, out);
    }
    last = here;
  };
  for (unsigned k = d.cap; k-- > 0;) put(head, 0, caps_[d.cap][k], -1);
  unsigned i = head;
  for (;;) {
    put(i, 1, 0, 1);
    const int next = blood.next(i);
    if (next < 0) break;
    for (unsigned k = 0; k < d.between; ++k) put(i, 1, between_[d.between][k] * w.now[i].half[1].reach, 1);
    put(i, 1, 1, 1);
    i = static_cast<unsigned>(next);
    for (unsigned k = d.between; k-- > 0;) put(i, 0, between_[d.between][k] * w.now[i].half[0].reach, -1);
  }
  for (unsigned k = 0; k < d.cap; ++k) put(i, 1, caps_[d.cap][k], 1);
  tip = out.corner_count;
  pole(w.now[i], old(i), 1, out);
  auto* f = out.faces.data() + out.face_count;
  for (unsigned k = 0; k < d.round; ++k, f += 3) f[0] = tip, f[1] = last + (k + 1 == d.round ? 0 : k + 1), f[2] = last + k;
  out.face_count += d.round * 3;
}

// ---- What is on a surface ----

unsigned Surface::cost(const Pool& p, const Look& look) {
  const unsigned d = dome_detail(p.wide * p.longer * look.pixels / std::max(1.f, (p.at - look.eye).length())), rows = d < 1 ? 2 : d < 3 ? 3 : 4;
  return kDomes[d] * (2 * rows - 1) + (p.trail ? (p.trail + 2u) * 8 : 0);
}

void Surface::dome(Pool& p, const Look& look, bool lies, Mesh& out) {
  const unsigned d = dome_detail(p.wide * p.longer * look.pixels / std::max(1.f, (p.at - look.eye).length())), round = kDomes[d];
  static constexpr float kRows[3][4] = {{.72f, 1}, {.45f, .82f, 1}, {.35f, .66f, .88f, 1}};
  const unsigned kind = d < 1 ? 0 : d < 3 ? 1 : 2, rows = kind + 2;
  need(out, round * rows + 1, round * (2 * rows - 1) * 3);
  const bool hangs = p.state == Pool::Hangs, runs = p.state == Pool::Runs || p.trail > 0;
  const Vec n = p.normal, a = p.along.dot(p.along) > .5f ? (p.along - n * p.along.dot(n)).unit() : Vec{}, forth = a.dot(a) > .5f ? a : n.cross(Vec{1, 0, 0}).unit({0, 1, 0});
  const Vec side = n.cross(forth);
  const Vec seen = p.fresh || lies ? p.at : p.seen;
  const float wide0 = p.fresh || lies ? p.wide : p.seen_wide, high0 = p.fresh || lies ? p.high : p.seen_high;
  // The tall ones are round, flat ones have a level top and a steeper rim. A run is a tear: round below, drawn out above.
  const float e = std::clamp(3.4f - 5 * p.high / std::max(p.wide, .01f), 2.f, 3.2f);
  const float behind = runs && !hangs ? 1.75f + std::min(1.2f, p.speed * .07f) : p.longer, rough = runs || hangs ? .05f : p.walled ? .13f : .24f;
  Dice dice(p.seed);
  const float phase[3] = {dice.roll() * 6.28f, dice.roll() * 6.28f, dice.roll() * 6.28f};
  const auto put = [&](Vec at, Vec normal, Vec before) {
    auto& c = out.corners[out.corner_count++];
    c.position[0] = at.x, c.position[1] = at.y, c.position[2] = at.z;
    c.normal[0] = normal.x, c.normal[1] = normal.y, c.normal[2] = normal.z;
    c.texcoord[0] = c.texcoord[1] = .5f;
    c.color = 0xffffffff;
    c.before[0] = before.x, c.before[1] = before.y, c.before[2] = before.z;
    c.last = 0;
  };
  const unsigned top = out.corner_count;
  put(p.at + n * p.high, n, seen + n * high0);
  float outline[40];
  for (unsigned k = 0; k < round; ++k) {
    const float angle = 2 * kPi * static_cast<float>(k) / static_cast<float>(round);
    outline[k] = 1 + rough * (.5f * std::sin(2 * angle + phase[0]) + .55f * std::sin(3 * angle + phase[1]) + .4f * std::sin(5 * angle + phase[2]) +
                              (d > 2 ? .3f * std::sin(8 * angle + phase[0] + phase[1]) : 0));
  }
  for (unsigned row = 0; row < rows; ++row) {
    const float u = kRows[kind][row], lift = 1 - std::pow(u, e), steep = e * std::pow(u, e - 1);
    for (unsigned k = 0; k < round; ++k) {
      const float x = circle_[round][k][0], y = circle_[round][k][1], longer = x < 0 ? behind : runs ? 1.f : p.longer;
      const Vec flat = forth * (x * longer * outline[k]) + side * (y * outline[k]);
      const float z = row + 1 == rows ? -.02f : p.high * lift, z0 = row + 1 == rows ? -.02f : high0 * lift;
      const Vec tilt = forth * (x / longer) + side * y;
      put(p.at + flat * (p.wide * u) + n * z, (n + tilt * (steep * p.high / std::max(p.wide, .01f))).unit(n), seen + flat * (wide0 * u) + n * z0);
    }
  }
  auto* f = out.faces.data() + out.face_count;
  for (unsigned k = 0; k < round; ++k, f += 3) f[0] = top, f[1] = top + 1 + (k + 1) % round, f[2] = top + 1 + k;
  out.face_count += round * 3;
  for (unsigned row = 0; row + 1 < rows; ++row) {
    const unsigned in = top + 1 + row * round, at = in + round;
    f = out.faces.data() + out.face_count;
    for (unsigned k = 0; k < round; ++k, f += 6) {
      const unsigned next = (k + 1) % round;
      f[0] = in + k, f[1] = at + next, f[2] = at + k;
      f[3] = in + k, f[4] = in + next, f[5] = at + next;
    }
    out.face_count += round * 6;
  }
}

// What a run left behind: a thin film, thicker in its middle, that goes up to the bead at its lower end.
void Surface::film(const Pool& p, bool lies, Mesh& out) {
  if (!p.trail) return;
  const unsigned points = p.trail + 2u;
  static constexpr float kAcross[5] = {-1, -.62f, 0, .62f, 1};
  need(out, points * 5, points * 24);
  const Vec n = p.wall, bead = p.fresh || lies ? p.at : p.seen;
  const auto where = [&](unsigned k) { return k == 0 ? p.film[0] : k <= p.trail ? p.film[k - 1] : p.at; };
  const float lift = p.state == Pool::Dries ? std::clamp(1 - p.age / kDrying, 0.f, 1.f) : 1;
  for (unsigned k = 0; k < points; ++k) {
    Vec at = where(k), along = where(std::min(k + 1, points - 1)) - where(k ? k - 1 : 0);
    along = (along - n * along.dot(n)).unit(p.down);
    float wide = k == 0 ? p.film_wide[0] * .5f : k <= p.trail ? p.film_wide[k - 1] : p.wide * .7f;
    if (k == 0) at = at - along * (p.film_wide[0] * .9f);
    const float high = (k == 0 ? .3f : 1.f) * std::min(.034f, wide * .16f) * lift;
    const Vec side = n.cross(along), before = k == points - 1 ? bead : at;
    for (unsigned m = 0; m < 5; ++m) {
      const float y = kAcross[m], z = m == 0 || m == 4 ? -.02f : high * (1 - y * y);
      auto& c = out.corners[out.corner_count++];
      const Vec offset = side * (y * wide) + n * z, normal = (n + side * (2 * high * y / std::max(wide, .02f))).unit(n), q = at + offset, o = before + offset;
      c.position[0] = q.x, c.position[1] = q.y, c.position[2] = q.z;
      c.normal[0] = normal.x, c.normal[1] = normal.y, c.normal[2] = normal.z;
      c.texcoord[0] = c.texcoord[1] = .5f;
      c.color = 0xffffffff;
      c.before[0] = o.x, c.before[1] = o.y, c.before[2] = o.z;
      c.last = 0;
    }
  }
  const unsigned first = out.corner_count - points * 5;
  for (unsigned k = 0; k + 1 < points; ++k)
    for (unsigned m = 0; m < 4; ++m) {
      const unsigned a = first + k * 5 + m, b = a + 1, c = a + 5, e = c + 1;
      auto* f = out.faces.data() + out.face_count;
      f[0] = a, f[1] = e, f[2] = c;
      f[3] = a, f[4] = b, f[5] = e;
      out.face_count += 6;
    }
}

// ---- A picture ----

void Surface::draw(Blood& blood, const Look& look, Mesh& out) {
  out.clear();
  const double now = blood.clock() + blood.owed();
  const float passed = static_cast<float>(std::clamp(now - drawn_, 0., .1));
  drawn_ = now;
  const unsigned n = blood.count();
  shapes(blood, look);
  auto& w = *work_;
  std::uint32_t colours = 0;
  // Whoever is drawn for the first time was where its speed says.
  for (unsigned i = 0; i < n; ++i) {
    colours |= 1u << (blood.tint(i) & 31);
    auto& old = blood.seen(i);
    if (old.radius > 0) continue;
    old = w.now[i];
    const Vec back = blood.moves(i) * -passed;
    old.at += back;
    for (auto& half : old.half) half.end += back;
    old.radius = std::max(old.radius, 1e-6f);
  }
  unsigned pools = 0;
  for (auto& p : blood.pools())
    if (p.state != Pool::Gone && !(p.still && p.state == Pool::Lies)) pools += cost(p, look), colours |= 1u << (p.colour & 31);
  // Fewer corners all round when there would be too many.
  float finer = 1;
  const unsigned room = kMostTriangles - std::min(pools, kMostTriangles / 2);
  for (unsigned k = 0; k < 8 && n; ++k, finer *= .62f) {
    unsigned all = 0;
    for (unsigned i = 0; i < n; ++i)
      if (blood.before(i) < 0) {
        float thick;
        const unsigned rows = rings(blood, i, finer, thick);
        all += 2 * rows * detail(thick).round;
      }
    if (all <= room) break;
  }
  for (unsigned c = 0; c < kMostColours; ++c) {
    if (!(colours >> c & 1)) continue;
    begin(out, c);
    for (unsigned i = 0; i < n; ++i) {
      if (blood.before(i) >= 0 || (blood.tint(i) & 31u) != c) continue;
      float thick;
      const unsigned rows = rings(blood, i, finer, thick);
      if (thick < 1e-3f || out.face_count / 3 + 2 * rows * detail(thick).round > kMostTriangles) continue;
      thread(blood, i, finer, out);
    }
    for (auto& p : blood.pools()) {
      if (p.state == Pool::Gone || (p.still && p.state == Pool::Lies) || (p.colour & 31u) != c || out.face_count / 3 + cost(p, look) > kMostTriangles) continue;
      film(p, false, out);
      dome(p, look, false, out);
      p.seen = p.at;
      p.seen_wide = p.wide;
      p.seen_high = p.high;
      p.fresh = false;
    }
    close(out);
  }
  for (unsigned i = 0; i < n; ++i) {
    auto& old = blood.seen(i);
    old = w.now[i];
    old.radius = std::max(old.radius, 1e-6f);
  }
}

void Surface::still(Blood& blood, const Look& view, Mesh& out) {
  out.clear();
  // It stays when somebody comes nearer: as fine as from three metres at least.
  Look look = view;
  const auto from = [&](const Pool& p) {
    const Vec away = view.eye - p.at;
    const float far = away.length();
    look.eye = far > 120 ? p.at + away * (120 / far) : view.eye;
  };
  // Coarser when all of them would be too much.
  for (unsigned k = 0; k < 6; ++k, look.pixels *= .7f) {
    unsigned all = 0;
    for (const auto& p : blood.pools())
      if (p.state == Pool::Lies) from(p), all += cost(p, look);
    if (all <= kMostTriangles) break;
  }
  for (unsigned c = 0; c < kMostColours; ++c) {
    begin(out, c);
    for (auto& p : blood.pools()) {
      if ((p.colour & 31u) != c) continue;
      from(p);
      p.still = p.state == Pool::Lies && out.face_count / 3 + cost(p, look) <= kMostTriangles;
      if (!p.still) continue;
      film(p, true, out);
      dome(p, look, true, out);
      p.fresh = true;
    }
    close(out);
  }
  blood.baked();
}

}  // namespace nl::fluid::blood
