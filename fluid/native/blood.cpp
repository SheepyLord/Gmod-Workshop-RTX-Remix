#include "blood.h"

#include <algorithm>
#include <utility>

namespace nl::fluid::blood {
namespace {

constexpr float kWeight = 600;     // the game's gravity
constexpr float kTension = 7.5f;   // surface tension over density, units^3/s^2: blood's (5.2e-5 m^3/s^2 is 3.2) for blood drawn a third larger than it is
constexpr float kThick = 3;        // how fast the parts of a thread come to one speed, a second
constexpr float kPinch = .046f;    // how fast a thread that is long for its width necks. .34 for a liquid without any toughness (Rayleigh): gone in three pictures
constexpr float kSlender = 24, kLonger = 40;  // from so many times its radius on it necks faster, and how soon much faster
constexpr float kBlob = .62f, kSwell = 30;    // a loose end draws the thread behind it so thin, and how fast
constexpr float kAir = .0004f;     // drag: a unit of way costs a drop of radius r this share of its speed, over r
constexpr float kFinest = .008f;   // a thread thinner than this tears
constexpr float kMost = 4;         // seconds a drop may fall
constexpr float kPiece = .12f;     // seconds of a way that are asked for at once
constexpr float kTogether = 8;     // units: who goes farther than that from the leader of its path gets one of its own
constexpr float kTells = .042f;    // radius of the smallest drop that leaves a mark
constexpr float kCrumbTells = .11f;  // and of one from a splash: it mostly lies in the mark of that
constexpr float kHolds = .030f;    // volume that a wall holds
constexpr float kFilm = .016f;     // how thick the film is that a run leaves behind
constexpr unsigned kMostWaiting = 256;

float ball(float volume) { return std::cbrt(volume * (3 / (4 * kPi))); }
float inside(float radius) { return radius * radius * radius * (4 * kPi / 3); }
float smooth(float a, float b, float x) {
  x = std::clamp((x - a) / (b - a), 0.f, 1.f);
  return x * x * (3 - 2 * x);
}
// A smooth line through random heights 0 to 1, one at each whole number.
float uneven(float x, std::uint32_t seed) {
  const float f = std::floor(x);
  const auto at = [&](int i) { return static_cast<float>(((static_cast<std::uint32_t>(i) * 374761393u + seed * 668265263u) * 2246822519u) >> 16) * (1.0f / 65536); };
  const int i = static_cast<int>(f);
  const float t = x - f;
  return at(i) + (at(i + 1) - at(i)) * t * t * (3 - 2 * t);
}

}  // namespace

Blood::Blood() : pools_(std::make_unique<std::array<Pool, kMostPools>>()) {
  asks_.reserve(256);
  waiting_.reserve(kMostWaiting);
}

void Blood::clear() {
  count_ = dead_ = offered_ = awake_ = 0;
  for (auto& w : ways_) w.state = Way::Free;
  for (auto& s : springs_) s.on = false;
  bool lay = false;
  for (auto& p : *pools_) {
    lay = lay || p.still;
    p.state = Pool::Gone;
    p.still = false;
  }
  asks_.clear();
  waiting_.clear();
  owed_ = 0;
  changed_ = lay;
  baked_ = clock_ - 9;
}

void Blood::retire(std::uint32_t mask) {
  const auto selected = [mask](unsigned colour) { return (mask & colour_bit(colour)) != 0; };
  for (auto& s : springs_)
    if (s.on && selected(s.says.colour)) s.on = false;
  for (unsigned i = 0; i < count_; ++i)
    if (selected(colour_[i])) drop(i);
  sweep();
  // Earlier replies still named entries of the old list. All have been processed by now.
  if (offered_) waiting_.erase(waiting_.begin(), waiting_.begin() + offered_);
  offered_ = 0;
  std::erase_if(waiting_, [&](const Waiting& w) { return selected(w.landing.colour); });
  awake_ = 0;
  for (auto& p : *pools_) {
    if (selected(p.colour)) {
      p.state = Pool::Gone;
      p.trail = 0;
    }
    awake_ += p.state != Pool::Gone && p.state != Pool::Lies;
  }
  changed_ = true;
  baked_ = clock_ - 9;  // do not leave a hidden family's still mesh up until the normal bake
}

// ---- Drops ----

void Blood::sized(unsigned i, float radius) {
  r_[i] = radius;
  volume_[i] = inside(radius);
  drag_[i] = kAir / radius;
  // Drawn out or flattened it swings back and forth until it is round: large ones slowly and for long, small ones are round at once.
  const float lasts = std::clamp(.26f * (radius / .2f) * (radius / .2f), .035f, .8f);
  const float swing = std::min(std::sqrt(8 * kTension / (radius * radius * radius)), 170.f);
  const float calm = std::min(1 / lasts, swing * .9f), w = std::sqrt(swing * swing - calm * calm);
  const float e = std::exp(-calm * kStep), c = std::cos(w * kStep), s = std::sin(w * kStep);
  wave_[0][i] = e * (c + calm / w * s);
  wave_[1][i] = e * s / w;
  wave_[2][i] = -e * swing * swing / w * s;
  wave_[3][i] = e * (c - calm / w * s);
  blunt_[i] = kStep / (.018f + .06f * radius);
}

int Blood::add(Vec at, Vec velocity, float radius, Kind kind, std::uint8_t colour, int way) {
  if (count_ >= kMostDrops) return -1;
  const unsigned i = count_++;
  x_[i] = at.x, y_[i] = at.y, z_[i] = at.z;
  vx_[i] = velocity.x, vy_[i] = velocity.y, vz_[i] = velocity.z;
  sized(i, radius);
  slow_[i] = 0, pull_[i] = kWeight, age_[i] = 0, life_[i] = .9f, pinch_[i] = 0;  // (without a way it would fall through floors)
  const Vec a = -velocity.unit();  // from its front to its back, as in a thread that flies ahead
  ax_[i] = a.x, ay_[i] = a.y, az_[i] = a.z;
  for (unsigned s = 0; s < 2; ++s) cap_[s][i] = rate_[s][i] = point_[s][i] = 0;
  next_[i] = prev_[i] = way_[i] = -1;
  colour_[i] = colour, kind_[i] = kind;
  seen_[i].radius = 0;
  if (way >= 0) joins(i, way);
  return static_cast<int>(i);
}

// Most necks are slow and a few are quick: a thread tears here and there, and its pieces run together to uneven drops. Were they alike it would become a
// dotted line.
void Blood::link(int front, int back, float most, Dice& d) {
  if (front < 0 || back < 0) return;
  next_[front] = static_cast<std::int16_t>(back);
  prev_[back] = static_cast<std::int16_t>(front);
  const float a = d.roll(), b = d.roll();
  pinch_[front] = .02f + most * a * a * a;
  haste_[front] = .12f + 2.4f * b * b * b * b;
}

// Takes it out of its thread. torn: its neighbours end as a thread does that tears.
void Blood::unlink(unsigned i, bool torn) {
  const int a = prev_[i], b = next_[i];
  prev_[i] = next_[i] = -1;
  const auto ends = [&](int k, unsigned side, float pinch) {
    point_[side][k] = 1, rate_[side][k] = 0;
    cap_[side][k] = std::max(0.f, gathers(pinch, (place(k) - place(i)).length() * .5f, r_[k]) / r_[k] - 1);
  };
  if (a >= 0) {
    next_[a] = -1;
    if (torn) ends(a, 1, pinch_[a]);
  }
  if (b >= 0) {
    prev_[b] = -1;
    if (torn) ends(b, 0, pinch_[i]);
  }
}

void Blood::drop(unsigned i) {
  if (kind_[i] == Dead) return;
  unlink(i, false);
  for (auto& s : springs_)
    if (s.last == static_cast<int>(i)) s.last = -1;
  kind_[i] = Dead;
  ++dead_;
  leaves(i);
}

void Blood::moved(unsigned from, unsigned to) {
  const auto take = [&](auto& row) { row[to] = row[from]; };
  for (auto* row : {&x_, &y_, &z_, &vx_, &vy_, &vz_, &drag_, &slow_, &pull_, &r_, &volume_, &age_, &life_, &pinch_, &haste_, &ax_, &ay_, &az_, &blunt_})
    take(*row);
  for (unsigned s = 0; s < 2; ++s) take(cap_[s]), take(rate_[s]), take(point_[s]);
  for (auto& row : wave_) take(row);
  take(next_), take(prev_), take(way_), take(colour_), take(kind_), take(seen_);
  const auto here = static_cast<std::int16_t>(to);
  if (next_[to] >= 0) prev_[next_[to]] = here;
  if (prev_[to] >= 0) next_[prev_[to]] = here;
  if (way_[to] >= 0 && ways_[way_[to]].leader == static_cast<int>(from)) ways_[way_[to]].leader = here;
  for (auto& s : springs_)
    if (s.last == static_cast<int>(from)) s.last = here;
}

void Blood::sweep() {
  if (!dead_) return;
  for (unsigned i = 0; i < count_;) {
    if (kind_[i] != Dead) {
      ++i;
      continue;
    }
    if (i != --count_) moved(count_, i);
  }
  dead_ = 0;
}

float Blood::fades(unsigned i) const {
  const float left = life_[i] - age_[i], over = kind_[i] == Mist ? life_[i] * .45f : .3f;
  return left < over ? std::max(0.f, left / over) : 1;
}

float Blood::sum() const {
  float all = 0;
  for (unsigned i = 0; i < count_; ++i) all += volume_[i];
  return all;
}

Stats Blood::stats() const {
  Stats s = stats_;
  s.drops = count_;
  for (unsigned i = 0; i < count_; ++i) s.threads += prev_[i] < 0 && next_[i] >= 0;
  for (const auto& w : ways_) s.ways += w.state != Way::Free;
  for (const auto& p : *pools_) s.pools += p.state != Pool::Gone, s.running += p.state == Pool::Runs;
  return s;
}

// ---- The way ahead ----

int Blood::open_way(Vec from, int leader) {
  for (unsigned i = 0; i < kMostWays; ++i) {
    auto& w = ways_[i];
    if (w.state != Way::Free) continue;
    w = {};
    w.state = Way::Open;
    w.from = from;
    w.known = clock_;
    w.leader = static_cast<std::int16_t>(leader);
    return static_cast<int>(i);
  }
  return -1;
}

void Blood::joins(unsigned i, int way) {
  way_[i] = static_cast<std::int16_t>(way);
  if (way < 0) return;
  ++ways_[way].users;
  life_[i] = kMost;
}

void Blood::leaves(unsigned i) {
  const int w = way_[i];
  way_[i] = -1;
  if (w < 0) return;
  auto& way = ways_[w];
  if (--way.users == 0) {
    way.state = Way::Free;
    return;
  }
  if (way.leader != static_cast<int>(i)) return;
  // The next one that goes this way is asked about from now on.
  way.leader = -1;
  for (unsigned k = 0; k < count_; ++k)
    if (way_[k] == w && kind_[k] != Dead) {
      way.leader = static_cast<std::int16_t>(k);
      break;
    }
}

// Who shares a path is there about where its leader is. One that goes elsewhere is asked for by itself from now on: it may meet the floor where the others meet a
// wall. there: where the leader will be, or comes down.
void Blood::stray(unsigned who, Vec there) {
  const Way w = ways_[who];
  const float seconds = static_cast<float>(w.asked - clock_);
  if (w.users < 2 || seconds <= 0) return;
  int other = -1;
  Vec others;
  for (unsigned i = 0; i < count_; ++i) {
    if (way_[i] != static_cast<int>(who) || w.leader == static_cast<int>(i) || kind_[i] == Dead) continue;
    const Vec from = place(i), to = ahead(i, seconds);
    Vec at = to;
    bool with = true;
    if (w.state == Way::Ends) {
      const float over = w.normal.dot(from) - w.distance, under = w.distance - w.normal.dot(to);
      with = under >= 0;
      if (over > 0 && with) at = from + (to - from) * (over / (over + under));
    }
    if (with && (at - there).dot(at - there) < kTogether * kTogether) continue;
    leaves(i);
    if (r_[i] < kTells) {  // nobody sees where it goes
      life_[i] = std::min(life_[i], age_[i] + .5f);
      continue;
    }
    if (other < 0 || (to - others).dot(to - others) > kTogether * kTogether) other = try_way(from, static_cast<int>(i)), others = to;
    const float life = age_[i] + .5f;
    joins(i, other);
    if (other < 0) life_[i] = std::min(life_[i], life);
  }
}

// Where it will be, were it alone.
Vec Blood::ahead(unsigned i, float seconds) const {
  Vec p = place(i), v = moves(i);
  const unsigned steps = std::clamp(static_cast<unsigned>(seconds * 60 + .99f), 1u, 24u);
  const float dt = seconds / static_cast<float>(steps);
  for (unsigned k = 0; k < steps; ++k) {
    const float keep = 1 / (1 + (drag_[i] * v.length() + slow_[i]) * dt);
    Vec w = v * keep;
    w.z -= pull_[i] * dt;
    p += (v + w) * (dt * .5f);
    v = w;
  }
  return p;
}

unsigned Blood::plan(unsigned most) {
  asks_.clear();
  std::array<std::pair<float, std::uint16_t>, kMostWays + kMostPools> due;
  unsigned n = 0, open = 0;
  for (unsigned i = 0; i < kMostWays; ++i) {
    const auto& w = ways_[i];
    if (w.leans && w.state == Way::Ends) due[n++] = {-1.f, static_cast<std::uint16_t>(i)};
    if (w.state != Way::Open || w.leader < 0) continue;
    ++open;
    const float left = static_cast<float>(w.known - clock_);
    if (left < .05f) due[n++] = {left, static_cast<std::uint16_t>(i)};
  }
  if (awake_)
    for (unsigned i = 0; i < kMostPools; ++i) {
      const auto& p = (*pools_)[i];
      if (p.state != Pool::Runs || p.ahead > 1) continue;
      const float left = (p.reach - p.went) / 40;
      if (left < .035f) due[n++] = {left, static_cast<std::uint16_t>(kMostWays + i)};
    }
  most = std::min(most, n);
  std::partial_sort(due.begin(), due.begin() + most, due.begin() + n);
  // With many of them each is asked for less often, and for more at once.
  const float piece = std::clamp(static_cast<float>(open) * frame_ / static_cast<float>(std::max(most, 1u)) * 1.2f, kPiece, .25f);
  for (unsigned k = 0; k < most; ++k) {
    const unsigned who = due[k].second;
    Ask a;
    a.who = static_cast<std::uint16_t>(who);
    if (who < kMostWays && ways_[who].state == Way::Ends) {
      a.about = About::Beyond, a.from = ways_[who].from, a.to = ways_[who].to;
    } else if (who < kMostWays) {
      auto& w = ways_[who];
      w.asked = std::max(w.known, clock_ - .1) + piece;
      w.to = ahead(static_cast<unsigned>(w.leader), static_cast<float>(w.asked - clock_));
      a.from = w.from, a.to = w.to;
      if ((a.to - a.from).dot(a.to - a.from) < 1e-4f) continue;
    } else {
      auto& p = (*pools_)[who - kMostWays];
      const Vec over = p.at + p.down * (p.reach - p.went) + p.normal * .45f;
      p.piece = 2.4f / static_cast<float>(1 << p.halving);
      a.about = p.ahead == 0 ? About::Along : About::Into;
      a.from = p.ahead == 0 ? over : over + p.down * p.piece;
      a.to = p.ahead == 0 ? over + p.down * p.piece : a.from - p.normal * 1.9f;
    }
    asks_.push_back(a);
  }
  return static_cast<unsigned>(asks_.size());
}

void Blood::answer(unsigned i, float share, Vec normal) {
  if (i >= asks_.size() || !std::isfinite(share) || !normal.valid(2)) return;
  const Ask a = asks_[i];
  const bool stands = share >= 0 && share < 1;
  if (a.about == About::Flight) {
    auto& w = ways_[a.who];
    if (w.state != Way::Open) return;
    const Vec n = normal.unit();
    if (stands && n.dot(a.to - a.from) < 0) {
      const Vec there = a.from + (a.to - a.from) * share;
      w.normal = n;
      w.distance = n.dot(there);
      w.state = Way::Ends;
      stray(a.who, there);
      return;
    }
    // Out of a wall it flies on; in the middle of a hill it is gone.
    if (share < 0 && ++w.solid >= 3) {
      for (unsigned k = 0; k < count_; ++k)
        if (way_[k] == static_cast<int>(a.who) && kind_[k] != Dead) stats_.lost += kind_[k] == Knot && r_[k] > kTells, drop(k);
      sweep();
      return;
    }
    if (share >= 0) w.solid = 0;
    w.from = a.to;
    w.known = w.asked;
    if (share >= 0) stray(a.who, a.to);
    return;
  }
  if (a.about == About::Beyond) {
    auto& w = ways_[a.who];
    w.leans = false;
    const Vec n = normal.unit();
    if (w.state == Way::Ends && stands && n.dot(a.to - a.from) < 0) w.corner = true, w.wall = n, w.wall_at = n.dot(a.from + (a.to - a.from) * share);
    return;
  }
  auto& p = (*pools_)[a.who - kMostWays];
  if (p.state != Pool::Runs || p.ahead > 1) return;
  if (a.about == About::Along) {
    if (!stands && share >= 0) {
      p.ahead = 1;
      return;
    }
    p.reach += std::max(0.f, share * p.piece - .25f);
    p.ahead = 2;
    return;
  }
  p.ahead = 0;
  const Vec n = normal.unit();
  if (stands && n.dot(p.normal) > .55f) {
    p.to = a.from + (a.to - a.from) * share;
    p.to_normal = n;
    p.turn = p.reach;
    p.reach += p.piece;
  } else if (++p.halving > 3) {
    p.ahead = 3;
  }
}

// ---- What happens ----

// What a hit throws, while it is made. A thread's shape is that of its knots' speeds: that is what it grows into as it flies.
struct Blood::Throw {
  Dice dice;
  unsigned first = 0, limit = 0;  // its drops
  unsigned threads = 0;
  float full = 1;                 // how thick
  std::uint8_t colour = 0;
  std::array<Vec, 24> speed;
  std::array<float, 24> radius;
};

// A way that something of the same hit takes already, if one goes nearly there and nearly as fast.
int Blood::along(const Throw& t, Vec speed, float alike) const {
  int way = -1;
  const float fast = speed.length();
  for (unsigned i = t.first; i < count_; ++i) {
    if (way_[i] < 0 || ways_[way_[i]].leader != static_cast<int>(i)) continue;
    const Vec other = moves(i);
    const float s = other.length(), like = speed.dot(other) / std::max(s * fast, 1.f) - .12f * std::abs(s / std::max(fast, 1.f) - 1);
    if (like > alike) alike = like, way = way_[i];
  }
  return way;
}

// A bent line from one speed to another, for so many knots.
void Blood::arc(Throw& t, Vec from, Vec to, unsigned n, float bend, float sway) {
  auto& d = t.dice;
  Vec a, b;
  const Vec over = to - from;
  across(over.unit(), a, b);
  const float angle = d.roll() * 6.28f, turns = d.between(2, 6), phase = d.roll() * 6.28f, l = over.length();
  const Vec curve = (a * std::cos(angle) + b * std::sin(angle)) * (l * bend * 4), wave = (b * std::cos(angle) - a * std::sin(angle)) * (l * sway);
  for (unsigned k = 0; k < n; ++k) {
    const float u = static_cast<float>(k) / static_cast<float>(n - 1);
    t.speed[k] = from + over * u + curve * (u * (1 - u)) + wave * (std::sin(turns * u + phase) * std::sin(kPi * u));
  }
}

// Those knots as a thread that has been on its way for a moment.
void Blood::strand(Throw& t, unsigned n, Vec from, float since, float most) {
  ++t.threads;
  int last = -1, way = -1;
  for (unsigned k = 0; k < n && count_ < t.limit; ++k) {
    if (k % 5 == 0) {
      const unsigned middle = k + std::min(2u, std::min(n - 1 - k, t.limit - count_ - 1));
      way = along(t, t.speed[middle], .985f);
      if (way < 0) way = try_way(from, static_cast<int>(count_ + middle - k));
    }
    const int i = add(from + t.speed[k] * since, t.speed[k], std::clamp(t.radius[k] * t.full, .02f, .45f), Knot, t.colour, way);
    link(last, i, most, t.dice);
    last = i;
  }
}

// A sheet of liquid that tears as it leaves: its rim, an arc that widens; fingers that run ahead of the rim, each with a drop at its tip; and trails that
// hang back towards the wound. curl: how far the arc bends round its way, half of it in radians: near 0 a flat fan, near pi an open cup.
void Blood::torn(Throw& t, Vec at, Vec way, unsigned drops, float speed, float wide, float thick, float curl) {
  auto& d = t.dice;
  Vec side, up;
  across(way, side, up);
  const unsigned limit = std::min(t.limit, count_ + drops), n = std::clamp(static_cast<unsigned>(static_cast<float>(drops) * (.11f + .06f * curl)), 4u, 24u);  // (few would show corners)
  const float turned = d.roll() * kPi, open = d.between(.6f, 1) * wide, middle = d.between(-.25f, .25f), since = d.between(.010f, .022f), arch = d.between(-.18f, .18f);
  const float bow = open / std::sin(std::min(curl, kPi / 2)), mean = std::sin(curl) / curl;
  const Vec fan = side * std::cos(turned) + up * std::sin(turned), over = way.cross(fan), from = at + way * .3f;
  std::array<Vec, 24> rim;
  for (unsigned k = 0; k < n; ++k) {
    const float x = static_cast<float>(k) / static_cast<float>(n - 1) * 2 - 1 + d.bell() * .35f / static_cast<float>(n), far = bow * d.between(.8f, 1.15f);
    const Vec off = fan * (far * std::sin(x * curl) + middle * open) + over * (far * (std::cos(x * curl) - mean) + arch + d.bell() * .06f);
    const float angle = std::min(off.length(), 1.35f);
    const Vec to = way * std::cos(angle) + off.unit(fan) * std::sin(angle) + Vec{0, 0, .1f};
    rim[k] = t.speed[k] = to.unit() * (speed * (1 - .3f * x * x) * d.between(.84f, 1.18f));
    t.radius[k] = thick * d.between(.55f, 1.15f);
  }
  // A skin has no corners: each knot goes half with its neighbours.
  for (unsigned k = 1; k + 1 < n; ++k) t.speed[k] = rim[k] * .5f + (rim[k - 1] + rim[k + 1]) * .25f;
  std::copy_n(t.speed.begin(), n, rim.begin());
  strand(t, n, from, since, .3f);
  std::array<std::uint8_t, 24> order;
  for (unsigned k = 0; k < n; ++k) order[k] = static_cast<std::uint8_t>(k);
  for (unsigned k = n; k > 1; --k) std::swap(order[k - 1], order[d.whole() % k]);
  for (unsigned k = 0; count_ + 3 <= limit && t.threads < kMostThreads; ++k) {
    const Vec root = rim[order[k % n]] * (k < n ? 1.f : d.between(.75f, 1.1f));
    Vec a, b;
    across(root.unit(), a, b);
    const Vec aside = (a * d.bell() + b * d.bell()) * root.length();
    unsigned m;
    if (d.roll() < .54f) {
      m = std::min(3 + d.whole() % 4, limit - count_);
      arc(t, root * d.between(1.14f, 1.75f) + aside * .2f, root, m, d.between(-.26f, .26f), .1f);
      const float tip = thick * d.between(1.1f, 2.6f);
      for (unsigned j = 0; j < m; ++j) t.radius[j] = tip * (j == 0 ? 1 : j + 1 < m ? d.between(.32f, .62f) : .5f);
    } else {
      m = std::min(4 + d.whole() % 6, limit - count_);
      arc(t, root, root * d.between(.14f, .62f) + aside * .12f, m, d.between(-.31f, .31f), .1f);
      const float fat = thick * d.between(.45f, 1.15f);
      for (unsigned j = 0; j < m; ++j) t.radius[j] = fat * d.between(.6f, 1.25f) * (1 - .45f * static_cast<float>(j) / static_cast<float>(m));
    }
    if (m < 2) break;
    strand(t, m, from, since, .2f);
  }
}

unsigned Blood::room(unsigned others, unsigned wanted) {
  const unsigned drops = others < kMostDrops ? std::min({(kMostDrops - others) / 2, wanted, 300u}) : 0;
  return drops < 12 ? 0 : drops;
}

unsigned Blood::hit(const Hit& what) {
  const unsigned drops = room(count_, what.drops);
  if (!drops || !what.at.valid() || !what.way.valid(2)) {
    ++stats_.refused;
    return 0;
  }
  ++stats_.hits;
  Throw t;
  t.dice = Dice(what.seed);
  t.first = count_;
  t.limit = count_ + drops;
  t.colour = what.colour;
  auto& d = t.dice;
  const float push = std::sqrt(std::clamp(what.gain, .3f, 3.f)), all = static_cast<float>(drops);
  t.full = std::cbrt(push);
  const Vec way = what.way.unit();
  Vec side, up;
  across(way, side, up);
  const auto near = [&](float wide) { return (side * d.bell() + up * d.bell()) * wide; };

  // Most goes on with the bullet, as an open cup and a flatter fan; some comes back towards whoever shot, wider and slower.
  torn(t, what.at, way, static_cast<unsigned>(all * .30f), d.between(105, 235) * push, .55f, .15f, d.between(.9f, 2.7f));
  if (drops >= 40) {
    torn(t, what.at, way, static_cast<unsigned>(all * .22f), d.between(90, 250) * push, .75f, .128f, d.between(.2f, 1.1f));
    torn(t, what.at, -way, static_cast<unsigned>(all * .16f), d.between(50, 135) * push, .85f, .095f, d.between(.9f, 2.7f));
  }
  // Threads by themselves.
  for (unsigned k = 0; k < static_cast<unsigned>(all * .018f + 1.5f) && count_ + 4 <= t.limit && t.threads < kMostThreads; ++k) {
    const Vec to = (way * (k % 3 == 2 ? -1.f : 1.f) + near(1.2f) + Vec{0, 0, .15f}).unit(), end = to + near(.3f);
    const float speed = d.between(70, 290) * push, fat = d.between(.045f, .105f);
    const unsigned m = std::min(4 + d.whole() % 6, t.limit - count_);
    arc(t, to * speed, end * (speed * d.between(.3f, .75f)), m, d.between(-.26f, .26f), .1f);
    for (unsigned j = 0; j < m; ++j) t.radius[j] = fat * (j == 0 ? d.between(1.3f, 2.2f) : d.between(.5f, 1.2f));
    strand(t, m, what.at, d.between(.008f, .02f), .2f);
  }
  // Single drops, few of them large; small ones go along with something of their kind.
  for (const unsigned to = t.first + static_cast<unsigned>(all * .88f); count_ < to;) {
    const bool back = count_ % 3 == 2;
    const float size = d.roll(), radius = (.026f + .12f * size * size * size) * t.full;
    const Vec v = (way * (back ? -1.f : 1.f) + near(back ? 1.1f : .8f) + Vec{0, 0, .12f}).unit() * ((back ? d.between(50, 180) : d.between(90, 340)) * push);
    int path = radius < .085f ? along(t, v, .955f) : -1;
    if (path < 0) path = try_way(what.at, static_cast<int>(count_));
    const int i = add(what.at + v * d.between(.004f, .02f), v, radius, Knot, what.colour, path);
    cap_[0][i] = d.between(0, .9f), cap_[1][i] = d.between(.2f, 1.5f), point_[1][i] = d.roll();
  }
  // And a mist that the air stops at once.
  while (count_ < t.limit) {
    const Vec to = (way * (d.roll() < .4f ? -1.f : 1.f) + near(1.1f)).unit();
    const int i = add(what.at + to * d.between(.2f, 1), to * (d.between(140, 420) * push), d.between(.014f, .03f), Mist, what.colour, -1);
    slow_[i] = d.between(7, 15), pull_[i] = kWeight * .3f, life_[i] = d.between(.25f, .65f);
  }
  return count_ - t.first;
}

bool Blood::fling(Vec at, Vec velocity, float radius, std::uint8_t colour) {
  if (!at.valid() || !velocity.valid(1e5f) || !(radius >= .01f) || radius > 2 || count_ >= kMostDrops) return false;
  const int i = add(at, velocity, radius, Knot, colour, -1);
  joins(static_cast<unsigned>(i), try_way(at, i));
  return true;
}

int Blood::try_way(Vec from, int leader) {
  const int w = open_way(from, leader);
  if (w < 0) ++stats_.blind;
  return w;
}

bool Blood::stream(std::uint32_t id, const Stream& says) {
  if (!id || !says.at.valid() || !says.way.valid(2) || !(says.seconds > 0) || !(says.strength > 0)) return false;
  Spring* s = nullptr;
  for (auto& k : springs_)
    if (k.on && k.id == id) s = &k;
  if (s) {
    s->says = says;
    return true;
  }
  for (auto& k : springs_)
    if (!k.on) s = &k;
  if (!s) return false;
  *s = Spring{};
  s->says = says;
  s->id = id;
  s->dice = Dice(says.seed);
  s->wander = s->dice.roll() * 100;
  s->on = true;
  return true;
}

void Blood::end(std::uint32_t id) {
  for (auto& s : springs_)
    if (s.on && s.id == id) s.on = false;
}

// A stream puts one knot after the other to the end of its thread. That it breaks up on its way is the thread's own doing.
void Blood::surge(Spring& s) {
  s.age += kStep;
  if (s.age >= s.says.seconds) {
    s.on = false;
    return;
  }
  const float fade = std::pow(1 - s.age / s.says.seconds, .6f), beat = std::sin(2 * kPi * s.says.beat * s.age);
  const float now = std::min(s.says.strength, 2.f) * fade * (s.says.beat > 0 ? .22f + .78f * std::pow(std::max(0.f, beat), 1.2f) : 1);
  const float speed = 45 + 165 * now, thick = .035f + .085f * now, apart = .55f + thick * 2;
  s.due += speed * kStep;
  while (s.due >= apart) {
    s.due -= apart;
    if (count_ + 2 >= kMostDrops) {
      s.last = -1;
      return;
    }
    Vec a, b;
    const Vec way = s.says.way.unit();
    across(way, a, b);
    const float t = s.age + s.wander;
    const Vec to = (way + a * (.03f * std::sin(t * 11) + .018f * s.dice.bell()) + b * (.03f * std::sin(t * 16 + 1) + .018f * s.dice.bell())).unit();
    const float radius = ball(kPi * thick * thick * apart) * s.dice.between(.55f, 1.3f) * (s.dice.roll() < .16f ? 1.5f : 1.f);
    if (s.knots++ % 6 == 0 || s.way < 0 || ways_[s.way].state == Way::Free) s.way = static_cast<std::int16_t>(try_way(s.says.at, static_cast<int>(count_)));
    const int i = add(s.says.at + to * s.due, to * (speed * s.dice.between(.965f, 1.035f)), radius, Knot, s.says.colour, s.way);
    if (s.last >= 0 && (place(s.last) - place(i)).length() < 4 * apart) link(s.last, i, .2f, s.dice);
    s.last = static_cast<std::int16_t>(i);
  }
}

// ---- A step ----

bool Blood::busy() const {
  if (count_ || awake_ || changed_ || !waiting_.empty()) return true;
  for (const auto& s : springs_)
    if (s.on) return true;
  return false;
}

std::uint32_t Blood::colours() const {
  std::uint32_t mask = 0;
  for (unsigned i = 0; i < count_; ++i) mask |= colour_bit(colour_[i]);
  for (const auto& w : waiting_) mask |= colour_bit(w.landing.colour);
  for (const auto& s : springs_)
    if (s.on) mask |= colour_bit(s.says.colour);
  for (const auto& p : *pools_)
    if (p.state != Pool::Gone) mask |= colour_bit(p.colour);
  return mask;
}

float Blood::rests() const {
  double first = 1e9;
  for (const auto& p : *pools_)
    if (p.state == Pool::Lies) first = std::min(first, p.until - clock_);
  return static_cast<float>(std::clamp(first, 0., 1e9));
}

void Blood::step(float seconds) {
  if (offered_) waiting_.erase(waiting_.begin(), waiting_.begin() + offered_);
  offered_ = 0;
  asks_.clear();
  if (!std::isfinite(seconds) || seconds <= 0) seconds = 0;
  if (!busy()) {  // Nobody asked for a step in all that time, and what lies has grown so much older.
    clock_ += seconds;
    owed_ = 0;
    for (auto& p : *pools_)
      if (p.state == Pool::Lies && p.until <= clock_) p.state = Pool::Dries, p.age = 0, changed_ = true, ++awake_;
  } else {
    seconds = std::min(seconds, .1f);
    if (seconds > 0) frame_ += (std::clamp(seconds, 1.0f / 400, 1.0f / 25) - frame_) * .1f;
    owed_ += seconds;
    while (owed_ >= kStep) {
      owed_ -= kStep;
      tick();
    }
  }
  if (waiting_.size() > 1)
    std::stable_sort(waiting_.begin(), waiting_.end(), [](const Waiting& a, const Waiting& b) { return a.landing.radius > b.landing.radius; });
  offered_ = std::min(static_cast<unsigned>(waiting_.size()), kMostLandings);
}

void Blood::tick() {
  clock_ += kStep;
  for (auto& s : springs_)
    if (s.on) surge(s);
  if (count_) {
    pull();
    fly();
    wobble();
    arrive();
    for (unsigned i = 0; i < count_; ++i)
      if ((age_[i] += kStep) >= life_[i]) stats_.lost += kind_[i] == Knot && r_[i] > kTells, drop(i);
    sweep();
  }
  awake_ = 0;
  for (auto& p : *pools_)
    if (p.state != Pool::Gone && (p.state != Pool::Lies || p.until <= clock_)) {
      lives(p);
      awake_ += p.state != Pool::Gone && p.state != Pool::Lies;
    }
}

// Weight, and the air, which slows small drops more than large ones.
void Blood::fly() {
  const unsigned n = count_;
  float *__restrict x = x_.data(), *__restrict y = y_.data(), *__restrict z = z_.data();
  float *__restrict vx = vx_.data(), *__restrict vy = vy_.data(), *__restrict vz = vz_.data();
  const float *__restrict drag = drag_.data(), *__restrict slow = slow_.data(), *__restrict weight = pull_.data();
  for (unsigned i = 0; i < n; ++i) {
    const float speed = std::sqrt(vx[i] * vx[i] + vy[i] * vy[i] + vz[i] * vz[i]);
    const float keep = 1 / (1 + (drag[i] * speed + slow[i]) * kStep);
    const float a = vx[i] * keep, b = vy[i] * keep, c = vz[i] * keep - weight[i] * kStep;
    x[i] += (vx[i] + a) * (kStep * .5f);
    y[i] += (vy[i] + b) * (kStep * .5f);
    z[i] += (vz[i] + c) * (kStep * .5f);
    vx[i] = a;
    vy[i] = b;
    vz[i] = c;
  }
}

// Threads. The skin pulls neighbours together, no faster than a loose end runs back. What is long for its width necks, and the neck ends in a tear: a thread
// becomes a row of drops, as far apart as four and a half times its width or more (Plateau, Rayleigh).
void Blood::pull() {
  for (unsigned i = 0; i < count_; ++i) {
    const int j = next_[i];
    if (j < 0) continue;
    const Vec d{x_[j] - x_[i], y_[j] - y_[i], z_[j] - z_[i]};
    const float l2 = d.dot(d);
    if (l2 < 1e-6f) continue;
    const float l = std::sqrt(l2), inv = 1 / l;
    const Vec to = d * inv;
    const float parts = (vx_[j] - vx_[i]) * to.x + (vy_[j] - vy_[i]) * to.y + (vz_[j] - vz_[i]) * to.z;  // how fast they part
    const float even = std::min(std::sqrt(std::min(volume_[i], volume_[j]) * inv * (1 / kPi)), std::min(r_[i], r_[j]) * 1.1f);
    const float neck = even * (1 - pinch_[i]), slender = l / even;
    const float force = kPi * kTension * kStep * neck;
    float a = force / volume_[i], b = force / volume_[j];
    const float most = std::max(0.f, std::sqrt(2 * kTension / std::max(neck, .02f)) + parts) * .5f;
    if (a + b > most) {
      const float s = most / (a + b);
      a *= s;
      b *= s;
    }
    const float calm = parts * (kThick * kStep) / (volume_[i] + volume_[j]);
    a += calm * volume_[j];
    b += calm * volume_[i];
    vx_[i] += to.x * a, vy_[i] += to.y * a, vz_[i] += to.z * a;
    vx_[j] -= to.x * b, vy_[j] -= to.y * b, vz_[j] -= to.z * b;
    if (slender > 4.5f) {
      const float over = std::max(0.f, slender - kSlender) * (1 / kLonger);
      pinch_[i] += pinch_[i] * (kPinch * kStep) * (haste_[i] + over * over) * std::sqrt(kTension / (even * even * even)) * smooth(4.5f, 9, slender);
    } else {
      pinch_[i] = std::max(.02f, pinch_[i] * (1 - 2 * kStep));
    }
    if ((prev_[i] < 0 || next_[j] < 0) && pinch_[i] < kBlob) pinch_[i] += (kBlob - pinch_[i]) * (kSwell * kStep);
    if (pinch_[i] >= 1 || neck < kFinest) tear(i, l);
    else if (parts < 3 && l < .6f * (r_[i] + r_[j])) merge(i, static_cast<unsigned>(j));
  }
}

void Blood::tear(unsigned i, float length) {
  const int j = next_[i];
  ++stats_.tears;
  const auto tangent = [&](unsigned k) {
    const Vec a = prev_[k] >= 0 ? place(prev_[k]) : place(k), b = next_[k] >= 0 ? place(next_[k]) : place(k);
    return (b - a).unit();
  };
  const Vec one = tangent(i), two = tangent(static_cast<unsigned>(j));
  ax_[i] = one.x, ay_[i] = one.y, az_[i] = one.z;
  ax_[j] = two.x, ay_[j] = two.y, az_[j] = two.z;
  next_[i] = prev_[j] = -1;
  float half = length * .5f;
  // Between two drops that part a small one is left.
  if (length > 2.6f * (r_[i] + r_[j]) && count_ < kMostDrops && dice_.roll() < .6f) {
    const float all = volume_[i] + volume_[j], share = dice_.between(.008f, .05f), radius = ball(all * share);
    if (radius > .016f) {
      const float a = volume_[i] * (1 - share), b = volume_[j] * (1 - share);
      sized(i, ball(a));
      sized(static_cast<unsigned>(j), ball(b));
      const int k = add((place(i) + place(j)) * .5f, (moves(i) + moves(j)) * .5f, radius, static_cast<Kind>(kind_[i]), colour_[i], way_[i]);
      life_[k] = life_[i], age_[k] = age_[i];
      const Vec to = (place(j) - place(i)).unit();
      ax_[k] = to.x, ay_[k] = to.y, az_[k] = to.z;
      for (unsigned s = 0; s < 2; ++s) cap_[s][k] = std::min(3.f, length * .13f / radius) - 1 + .2f, point_[s][k] = 1;
      half = length * .36f;
    }
  }
  cap_[1][i] = gathers(pinch_[i], half, r_[i]) / r_[i] - 1, rate_[1][i] = 0, point_[1][i] = 1;
  cap_[0][j] = gathers(pinch_[i], half, r_[j]) / r_[j] - 1, rate_[0][j] = 0, point_[0][j] = 1;
}

// Two that ran together are one, and as long as they were.
void Blood::merge(unsigned i, unsigned j) {
  const float a = volume_[i], b = volume_[j], all = a + b, sa = a / all, sb = b / all;
  const Vec p = place(i) * sa + place(j) * sb, v = moves(i) * sa + moves(j) * sb, to = (place(j) - place(i)).unit();
  const float l = (place(j) - place(i)).length(), radius = ball(all);
  const float front = (l * sb + r_[i] * (1 + (prev_[i] < 0 ? cap_[0][i] : 0))) / radius - 1, back = (l * sa + r_[j] * (1 + (next_[j] < 0 ? cap_[1][j] : 0))) / radius - 1;
  const float pinch = pinch_[j], haste = haste_[j];
  const int after = next_[j];
  next_[j] = -1;
  prev_[j] = -1;
  next_[i] = static_cast<std::int16_t>(after);
  if (after >= 0) prev_[after] = static_cast<std::int16_t>(i);
  pinch_[i] = pinch;
  haste_[i] = haste;
  for (auto& s : springs_)
    if (s.last == static_cast<int>(j)) s.last = static_cast<std::int16_t>(i);
  drop(j);
  sized(i, radius);
  x_[i] = p.x, y_[i] = p.y, z_[i] = p.z;
  vx_[i] = v.x, vy_[i] = v.y, vz_[i] = v.z;
  ax_[i] = to.x, ay_[i] = to.y, az_[i] = to.z;
  cap_[0][i] = front, cap_[1][i] = back;
  point_[0][i] = point_[1][i] = 0;
}

// A drop's two ends swing about its round shape.
void Blood::wobble() {
  const unsigned n = count_;
  const float *__restrict a = wave_[0].data(), *__restrict b = wave_[1].data(), *__restrict c = wave_[2].data(), *__restrict d = wave_[3].data();
  const float* __restrict blunt = blunt_.data();
  for (unsigned s = 0; s < 2; ++s) {
    float *__restrict x = cap_[s].data(), *__restrict v = rate_[s].data(), *__restrict tips = point_[s].data();
    for (unsigned i = 0; i < n; ++i) {
      const float at = a[i] * x[i] + b[i] * v[i], rate = c[i] * x[i] + d[i] * v[i];
      x[i] = std::max(at, -.5f);
      v[i] = rate;
      tips[i] = std::max(0.f, tips[i] - blunt[i]);
    }
  }
}

// ---- Coming down ----

void Blood::arrive() {
  for (unsigned i = 0; i < count_; ++i) {
    if (way_[i] < 0 || kind_[i] == Dead) continue;
    const auto& w = ways_[way_[i]];
    if (w.state != Way::Ends) continue;
    const auto comes = [&](Vec n, float distance) {
      const float over = n.x * x_[i] + n.y * y_[i] + n.z * z_[i] - distance;
      if (over > r_[i] * .4f || n.dot(moves(i)) >= 0) return false;
      land(i, n, over);
      return true;
    };
    if (!w.corner || !comes(w.wall, w.wall_at)) comes(w.normal, w.distance);
  }
}

void Blood::land(unsigned i, Vec normal, float over) {
  Waiting w;
  auto& l = w.landing;
  l.colour = colour_[i];
  l.normal = normal;
  l.velocity = moves(i);
  l.radius = r_[i];
  // Where on its way it met the surface, no farther back than a tenth of a second.
  const float into = -normal.dot(l.velocity);
  l.at = place(i) - l.velocity * std::clamp(-over / std::max(into, 1.f), 0.f, .1f);
  l.since = std::min(age_[i], .06f);
  w.volume = volume_[i];
  w.age = age_[i];
  w.kind = static_cast<Kind>(kind_[i]);
  if (r_[i] >= (w.kind == Crumb ? kCrumbTells : kTells) && waiting_.size() < kMostWaiting) waiting_.push_back(w);
  const int a = prev_[i], b = next_[i];
  const auto turn = [&](int k) {  // what is left of the thread ends there, along itself
    if (k < 0) return;
    const Vec from = prev_[k] >= 0 ? place(prev_[k]) : place(k), to = next_[k] >= 0 ? place(next_[k]) : place(k), t = (to - from).unit();
    ax_[k] = t.x, ay_[k] = t.y, az_[k] = t.z;
  };
  turn(a);
  turn(b);
  unlink(i, true);
  drop(i);
}

void Blood::missed(unsigned i) {
  if (i >= offered_ || waiting_[i].kind == Dead) return;
  auto& w = waiting_[i];
  if (w.landing.kind == Landing::Drop) {
    const int k = add(w.landing.at, w.landing.velocity, w.landing.radius, w.kind, w.landing.colour, -1);
    if (k >= 0) {
      joins(static_cast<unsigned>(k), try_way(w.landing.at, k));
      age_[k] = w.age + .5f;  // each time takes something of its life: where nothing is ever found it would come down for ever
    }
  }
  w.kind = Dead;
}

void Blood::landed(unsigned i, Vec at, Vec normal, std::uint32_t thing, bool stays) {
  if (i >= offered_ || waiting_[i].kind == Dead) return;
  const Waiting w = waiting_[i];
  waiting_[i].kind = Dead;
  if (w.landing.kind != Landing::Drop || !at.valid() || !normal.valid(2)) return;
  ++stats_.landings;
  if (!stays) return;
  const Vec n = normal.unit();
  float volume = w.volume;
  splash(w, at, n, volume);
  gather(w, at, n, thing, volume);
}

// A drop that comes down hard throws a crown: a ring of its liquid that widens and rises, fingers on it that let their drops go, and then the ring tears.
// Where it came in flat all of it leans ahead. A small one throws a few drops.
void Blood::splash(const Waiting& w, Vec at, Vec normal, float& volume) {
  const Vec v = w.landing.velocity;
  const float r = w.landing.radius, into = -normal.dot(v), hard = r * into * into;
  if (w.kind == Crumb || r < .065f || hard < 1100) return;
  const bool ring = r > .15f && hard > 2500;
  const unsigned n = ring ? (r < .24f ? 9u : 12u) : std::min(3 + static_cast<unsigned>((hard - 1100) / 1500), 7u);
  if (count_ + n * 4 > kMostDrops) return;
  const int path = open_way(at, -1);
  if (path < 0) return;
  ways_[path].state = Way::Ends;  // back onto the same surface
  ways_[path].normal = normal;
  ways_[path].distance = normal.dot(at);
  ++stats_.splashes;
  auto& d = dice_;
  const Vec along = v + normal * into;
  const float slides = along.length(), flat = slides / (slides + into + 1), wide = std::min(into * d.between(.11f, .16f), 46.f), high = std::min(into * d.between(.13f, .18f), 56.f);
  const Vec carried = along * (.75f * std::min(1.f, 120 / std::max(slides, 1.f)));
  Vec a, b;
  across(normal, a, b);
  const Vec forth = slides > 1 ? along * (1 / slides) : a;
  if (slides > 60) ways_[path].leans = true, ways_[path].from = at + normal * 1.5f, ways_[path].to = ways_[path].from + forth * 90;
  const float first = d.roll() * 6.28f;
  const auto out = [&](float angle) { return a * std::cos(angle) + b * std::sin(angle); };
  const auto speed = [&](Vec to, float more) {
    const float ahead = std::max(.12f, 1 + 1.1f * flat * to.dot(forth));
    return to * (wide * ahead * more * d.between(.88f, 1.12f)) + normal * (high * std::min(1.15f, ahead) * more * d.between(.82f, 1.16f)) + carried * (.55f + .45f * ahead);
  };
  const auto put = [&](Vec to, Vec moves, float radius) {
    radius = std::max(radius, .018f);
    const int i = add(at + to * (r * .9f) + normal * .05f + moves * .004f, moves, radius, Crumb, w.landing.colour, path);
    if (i >= 0) life_[i] = 1.2f, volume -= inside(radius);
    return i;
  };
  if (ring) {
    std::array<Vec, 13> rim, to;
    int last = -1;
    for (unsigned k = 0; k <= n; ++k) {
      to[k] = out(first + static_cast<float>(k % n) * (2 * kPi / static_cast<float>(n)));
      rim[k] = k < n ? speed(to[k], 1) : rim[0];
      const int i = put(to[k], rim[k], r * d.between(.19f, .30f));
      link(last, i, .2f, d);
      last = i;
    }
    for (unsigned k = 0; k < n; ++k) {
      if (d.roll() < .42f) continue;
      const Vec tip = rim[k] * d.between(1.3f, 1.95f);
      const unsigned m = d.roll() < .5f ? 3 : 2;
      last = -1;
      for (unsigned j = 0; j < m; ++j) {
        const int i = put(to[k], tip + (rim[k] - tip) * (static_cast<float>(j) / static_cast<float>(m - 1)), r * (j ? .13f : d.between(.20f, .34f)));
        link(last, i, .2f, d);
        last = i;
      }
    }
  } else {
    for (unsigned k = 0; k < n; ++k) {
      const Vec to = out(first + (static_cast<float>(k) + d.between(-.3f, .3f)) * (2 * kPi / static_cast<float>(n)));
      const int i = put(to, speed(to, d.between(.8f, 1.7f)), r * d.between(.14f, .30f));
      if (i >= 0) cap_[0][i] = .3f, cap_[1][i] = 1, point_[1][i] = 1;
    }
  }
  volume = std::max(volume, w.volume * .5f);
  if (ways_[path].users == 0) ways_[path].state = Way::Free;
}

// ---- On a surface ----

namespace {

// Half its width once it has spread: flat on a floor, rounder where it hangs or runs.
float spread(const Pool& p) {
  const float wide = p.walled ? 1.28f : 2.35f;
  return wide * std::cbrt(p.volume / p.longer);
}
float height(const Pool& p, float wide) { return p.volume / (.5f * kPi * wide * wide * p.longer); }

}  // namespace

Pool* Blood::free_pool() {
  Pool* old = nullptr;
  for (auto& p : *pools_) {
    if (p.state == Pool::Gone && !p.still) return &p;
    if (p.state == Pool::Lies && (!old || p.until < old->until)) old = &p;
  }
  if (old) {
    changed_ = changed_ || old->still;
    old->still = false;  // the next still mesh is without it
  }
  return old;
}

void Blood::gather(const Waiting& w, Vec at, Vec normal, std::uint32_t thing, float volume) {
  const float r = w.landing.radius, steep = std::sqrt(std::max(0.f, 1 - normal.z * normal.z));
  if (volume < .0011f) return;
  volume *= steep > .25f ? .9f : .3f;  // on a floor most of it is in the stain, and what stands on that is a thin gloss
  Pool* near = nullptr;
  float nearest = 1e9f;
  for (auto& p : *pools_) {
    if (p.state == Pool::Gone || p.state == Pool::Dries || p.thing != thing || p.colour != w.landing.colour || p.normal.dot(normal) < .9f) continue;
    const float far = (p.at - at).length() - p.wide - r * 1.7f - .12f;
    if (far < 0 && far < nearest) nearest = far, near = &p;
  }
  if (near) {
    auto& p = *near;
    p.volume = std::min(p.volume + volume, 1.2f);
    p.until = clock_ + dice_.between(38, 70);
    if (p.state == Pool::Lies) {
      p.state = Pool::Spreads, p.age = 0, ++awake_;
      changed_ = changed_ || p.still;
      p.at = p.at + (at - p.at) * (volume / p.volume * .7f);
      p.fresh = true;
    }
    return;
  }
  if (volume < (steep > .25f ? .0016f : .0008f)) return;
  // Before there is no more room the oldest dries early: taken away for a new one it would vanish before somebody's eyes.
  unsigned used = 0;
  Pool* old = nullptr;
  for (auto& p : *pools_) {
    used += p.state != Pool::Gone;
    if (p.state == Pool::Lies && p.until > clock_ && (!old || p.until < old->until)) old = &p;
  }
  if (used >= kMostPools - 24 && old) old->until = clock_;
  Pool* p = free_pool();
  if (!p) return;
  *p = {};
  p->state = Pool::Spreads;
  p->colour = w.landing.colour;
  p->thing = thing;
  p->at = at;
  p->normal = p->wall = normal;
  p->walled = steep > .25f;
  p->down = (Vec{0, 0, -1} - normal * -normal.z).unit({0, 0, 0});
  const Vec v = w.landing.velocity;
  const float into = std::max(1.f, -normal.dot(v)), speed = std::max(into, v.length());
  p->along = (v + normal * into).unit({0, 0, 0});
  p->longer = p->walled ? std::clamp(std::sqrt(speed / into), 1.f, 1.6f) : std::clamp(speed / into, 1.f, 2.6f);
  if (p->along.dot(p->along) < .5f) p->longer = 1, p->along = p->walled ? p->down : normal.cross(std::abs(normal.x) < .8f ? Vec{1, 0, 0} : Vec{0, 1, 0}).unit();
  p->volume = volume;
  p->wide = r * 1.05f;
  p->high = r * .8f;
  p->seed = dice_.whole();
  p->holds = kHolds * dice_.between(.7f, 1.5f) / std::max(steep, .35f);
  p->until = clock_ + dice_.between(38, 70);
  ++awake_;
}

void Blood::lives(Pool& p) {
  p.age += kStep;
  switch (p.state) {
    case Pool::Spreads: {
      const float wide = spread(p), high = height(p, wide);
      p.wide += (wide - p.wide) * .22f;
      p.high += (high - p.high) * .26f;
      if (p.age < .16f) break;
      p.wide = wide;
      p.high = high;
      if (p.normal.z < -.5f && p.volume > .014f) {
        p.state = Pool::Hangs, p.halving = 0, p.age = 0;
        p.next = clock_ + .2 + .5 * uneven(1.5f, p.seed);
      } else if (p.walled && p.normal.z >= -.5f && p.volume > p.holds) {
        p.state = Pool::Runs, p.age = 0, p.speed = 0, p.reach = p.turn = p.went;
        p.ahead = p.halving = 0;
        p.to_normal = {};
        p.from = p.at;
      } else {
        rest(p);
      }
      break;
    }
    case Pool::Runs: run(p); break;
    case Pool::Hangs: {
      // It swells, lets go, and takes longer for each next one.
      const float left = static_cast<float>(p.next - clock_), wide = spread(p);
      p.wide += (wide * .85f - p.wide) * .06f;
      p.high += (std::min(1.5f * p.wide, height(p, wide) * (2.6f - std::clamp(left * 3, 0.f, 1.4f))) - p.high) * .08f;
      if (left > 0) break;
      if (p.volume < .011f || p.halving >= 6) {
        rest(p);
        break;
      }
      const float volume = std::min(p.volume * .8f, .016f + .028f * uneven(static_cast<float>(p.halving), p.seed));
      drip(p, volume);
      p.volume -= volume;
      p.high *= .45f;
      p.next = clock_ + .34 * std::pow(1.5, p.halving) * (.7 + .7 * uneven(static_cast<float>(p.halving) + 9, p.seed));
      ++p.halving;
      break;
    }
    case Pool::Dries:
      p.high -= p.high * std::min(1.f, 1.6f * kStep / std::max(.05f, kDrying - p.age));
      if (p.age >= kDrying) p.state = Pool::Gone, p.trail = 0;
      break;
    case Pool::Lies:
      p.state = Pool::Dries, p.age = 0;
      changed_ = changed_ || p.still;
      break;
    case Pool::Gone: break;
  }
}

void Blood::rest(Pool& p) {
  if (p.trail) mark(p);
  p.state = Pool::Lies;
  p.speed = 0;
  p.until = std::max(p.until, clock_ + 20);
  changed_ = true;
}

// What a run leaves for good are long marks along its way, told when it has come so far and when it ends.
void Blood::mark(Pool& p) {
  const Vec way = p.at - p.from;
  if (way.dot(way) < 1.8f * 1.8f || waiting_.size() >= kMostWaiting) return;
  Waiting w;
  w.landing.kind = Landing::Run;
  w.landing.colour = p.colour;
  w.landing.at = p.at;
  w.landing.normal = p.normal;
  w.landing.velocity = way;
  w.landing.radius = std::max(.12f, p.film_wide[p.trail / 2]);
  w.landing.thing = p.thing;
  waiting_.push_back(w);
  p.from = p.at;
}

// Down a wall: faster the more it is, by fits and starts as it finds its way, and it leaves some of itself behind until the wall holds the rest.
void Blood::run(Pool& p) {
  const float full = p.volume / p.holds, slope = std::sqrt(std::max(0.f, 1 - p.normal.z * p.normal.z));
  const float pace = .12f + 1.7f * std::pow(uneven(p.went * .55f + 7, p.seed), 1.6f);
  const float want = full < .42f ? 0 : std::min(26.f, 8 * std::pow(full, .85f) * pace) * slope;
  p.speed += (want - p.speed) * (kStep / .14f);
  float way = p.speed * kStep;
  if (p.went + way >= p.reach) {
    way = std::max(0.f, p.reach - p.went);
    if (p.ahead == 3) {  // Over an edge: it hangs there.
      if (p.trail) mark(p);
      p.state = Pool::Hangs, p.halving = 0, p.age = 0;
      p.next = clock_ + .15 + .3 * uneven(3, p.seed);
      p.normal = (p.normal + Vec{0, 0, -1.1f}).unit();
      return;
    }
    if (p.ahead == 2) {
      rest(p);
      return;
    }
    p.speed *= .5f;  // nobody has told yet
  }
  if (full < .42f && p.speed < .4f) {
    rest(p);
    return;
  }
  const Vec side = p.normal.cross(p.down);
  const float lean = (uneven(p.went * .34f, p.seed + 77) - .5f) * .32f;
  p.at += (p.down + side * lean) * way;
  p.went += way;
  if (p.to_normal.dot(p.to_normal) > .5f && p.went >= p.turn) {  // the next piece of its surface
    p.normal = p.wall = p.to_normal;
    p.at = p.at - p.normal * p.normal.dot(p.at - p.to);
    p.down = (Vec{0, 0, -1} - p.normal * -p.normal.z).unit({0, 0, 0});
    p.to_normal = {};
  }
  const float wide = spread(p), high = height(p, wide);
  p.wide += (wide * .92f - p.wide) * .05f;
  p.high += (high * 1.15f - p.high) * .05f;
  p.longer += (1 - p.longer) * .03f;
  p.along = p.down;
  const float narrow = std::max(.06f, p.wide * (.24f + .16f * uneven(p.went * .8f, p.seed + 5)));
  p.volume -= std::min(p.volume * .5f, way * 2 * narrow * kFilm);
  // Its film: one place after the other; when there is no room for more, every second one of the older half goes.
  if (!p.trail || (p.film[p.trail - 1] - p.at).dot(p.film[p.trail - 1] - p.at) > .7f * .7f) {
    if (p.trail == kMostTrail) {
      unsigned to = 1;
      for (unsigned k = 2; k < kMostTrail; k += k < kMostTrail / 2 ? 2 : 1) p.film[to] = p.film[k], p.film_wide[to++] = p.film_wide[k];
      p.trail = static_cast<std::uint8_t>(to);
    }
    p.film[p.trail] = p.at;
    p.film_wide[p.trail] = p.trail ? narrow : narrow * 1.3f;
    ++p.trail;
  }
  if ((p.at - p.from).dot(p.at - p.from) > 9 * 9) mark(p);
}

void Blood::drip(Pool& p, float volume) {
  const float r = ball(volume);
  const int i = add(p.at + p.normal * .05f + Vec{0, 0, -(p.high * std::abs(p.normal.z) + r * .6f)}, {0, 0, -8}, r, Knot, p.colour, -1);
  if (i < 0) return;
  ++stats_.drips;
  joins(static_cast<unsigned>(i), try_way(p.at + p.normal * .2f, i));
  // Its upper end is the thread it hung by.
  ax_[i] = 0, ay_[i] = 0, az_[i] = -1;
  cap_[0][i] = 1.6f, point_[0][i] = 1;
  cap_[1][i] = -.05f;
}

void Blood::let_go(std::uint32_t thing, Vec velocity) {
  if (!thing || !velocity.valid(1e5f)) return;
  for (auto& p : *pools_) {
    if (p.state == Pool::Gone || p.thing != thing) continue;
    if (p.volume > .006f && p.state != Pool::Dries) {
      const Vec v = velocity + p.normal * 12 + Vec{dice_.bell(), dice_.bell(), dice_.bell()} * 15;
      const int i = add(p.at + p.normal * .3f, v, std::min(.24f, ball(p.volume)), Knot, p.colour, -1);
      if (i >= 0) {
        joins(static_cast<unsigned>(i), try_way(p.at + p.normal * .3f, i));
        cap_[0][i] = .8f, cap_[1][i] = .8f;
      }
    }
    p.state = Pool::Gone;
    p.trail = 0;
    changed_ = changed_ || p.still;
  }
}

}  // namespace nl::fluid::blood
