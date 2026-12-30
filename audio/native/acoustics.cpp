#include "acoustics.h"

#include "loudness.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <limits>

namespace nl::audio {
namespace {

constexpr float kPi = 3.14159265f;
constexpr float kReach = 60000;                                   // units
constexpr float kNear = .5f / kMetres;                            // nothing is reckoned nearer than half a metre
constexpr float kUnitsPerSecond = kSpeedOfSound / kMetres;
constexpr float kLongest = 7000 / kSamplesPerUnit;                // the longest detour of a reflection with a place of its own (0.16 s)
constexpr float kWallShare = .42f;                                // of what a wall really takes: the rest of a map would fall silent
constexpr float kEdgeShare = .6f;                                 // of what an edge takes: a door has two of them, and a lintel
constexpr float kEarlyMost = .35f;                                 // all reflections together, to the straight sound (power)
constexpr int kDeep = 8;                                          // reflections of a path whose places are kept,
constexpr int kFollowed = 24;                                     // and how many it is followed for
constexpr float kBin = .025f * kUnitsPerSecond;

float step(float seconds, float constant) { return 1 - std::exp(-seconds / constant); }
void glide(float& a, float b, float k) { a += (b - a) * k; }
void glide(Bands& a, const Bands& b, float k) {
  for (int i = 0; i < kBands; ++i) a[i] += (b[i] - a[i]) * k;
}

// Directions spread evenly over the ball, any number of them.
V3 spread(int i, int n) {
  const float z = 1 - (2 * static_cast<float>(i) + 1) / static_cast<float>(n), r = std::sqrt(std::max(1 - z * z, 0.0f)), a = static_cast<float>(i) * 2.39996323f;
  return {r * std::cos(a), r * std::sin(a), z};
}
void base(V3 n, V3& a, V3& b) {
  a = unit(std::abs(n.z) < .9f ? n.cross({0, 0, 1}) : n.cross({1, 0, 0}));
  b = n.cross(a);
}

// How loud a sound is over a longer way, to how loud the game makes it here: between what distance does and what the game makes of distance, which
// for a shot is next to nothing.
float over(float multiplier, float here, float there) {
  here = std::max(here, kNear), there = std::max(there, here);
  const float real = here / there;
  if (multiplier <= 0) return real;
  return std::sqrt(real * game_gain(multiplier, there) / std::max(game_gain(multiplier, here), 1e-4f));
}
// How loud a tail is played. `share`: its power to the straight sound's if nothing stood between the source and the walls the listener's paths met;
// `lit`: how much of that light really falls there. In the bare rooms of a map the tail of a sound ten metres away is a hundred times the sound itself.
// Up to a twenty-fifth it is played as it is, above that four decibels become one, a little more for what is as loud as a shot; but what a wall or a
// doorway keeps from the source counts in full, and most for high tones: that is how one hears that a sound is next door.
float ringing(float level, float share, float lit, int band) {
  if (share <= 1e-6f || lit <= 1e-5f) return 0;
  constexpr float kKnee = -14, kSlope[kBands] = {.8f, 1, 1.3f};
  const float real = 10 * std::log10(share);
  const float played = real < kKnee ? real : kKnee + (real - kKnee) * .25f + std::clamp((level - 90) / 50, 0.0f, 1.0f) * 5;
  return from_db(std::min(played, 0.0f) + 10 * std::log10(std::min(lit, 1.0f)) * kSlope[band]);
}

Bands kept(Matter matter) {
  Bands k;
  for (int b = 0; b < kBands; ++b) k[b] = 1 - material(matter).absorbs[b];
  return k;
}
// What a surface gives back in one direction, as an amplitude.
Bands mirrored(Matter matter) {
  const Material& m = material(matter);
  Bands g;
  // (small roughness is nothing to a deep tone)
  for (int b = 0; b < kBands; ++b) g[b] = std::sqrt((1 - m.absorbs[b]) * (1 - m.scatters * (b == 0 ? .3f : b == 1 ? .7f : 1.0f)));
  return g;
}

}  // namespace

std::uint32_t Acoustics::Random::next() {
  const std::uint64_t old = state;
  state = old * 6364136223846793005ull + 0xda3e39cb94b95bdbull;
  const auto mixed = static_cast<std::uint32_t>(((old >> 18) ^ old) >> 27);
  const auto turn = static_cast<std::uint32_t>(old >> 59);
  return (mixed >> turn) | (mixed << ((32 - turn) & 31));
}
V3 Acoustics::Random::direction() {
  const float z = 1 - 2 * real(), r = std::sqrt(std::max(1 - z * z, 0.0f)), a = 2 * kPi * real();
  return {r * std::cos(a), r * std::sin(a), z};
}

Acoustics::Effort Acoustics::effort(int quality, bool first) {
  if (first) return {0, 8, 64, 0, 12, 0, 32};
  constexpr Effort of[3] = {{48, 8, 32, 4, 12, 0, 24}, {96, 12, 64, 8, 18, 4, 40}, {224, 16, 96, 16, 28, 12, 72}};
  return of[std::clamp(quality, 0, 2)];
}

Acoustics::Acoustics() : decay_(static_cast<std::size_t>(kBands) * kBins, 0.0f) {
  room_.side.fill(1.0f / kSides);
  side_ = room_.side;
  answers_ = known_.answers = std::make_shared<Answers>();
}

void Acoustics::start_over() {
  std::ranges::fill(decay_, 0.0f);
  room_ = {};
  room_.side.fill(1.0f / kSides);
  side_ = room_.side;
  walked_ = false;
  sources_.clear();
}
static bool numbers(const RoomAnswer& room) {
  float sum = room.open;
  for (const float v : room.decay.v) sum += v;
  for (const float v : room.side) sum += v;
  for (int i = 0; i < room.echoes; ++i) {
    const Reflection& e = room.echo[static_cast<std::size_t>(i)];
    sum += e.delay + e.gain[0] + e.gain[1] + e.gain[2] + e.direction.x + e.direction.y + e.direction.z;
  }
  return std::isfinite(sum);
}

// ---- between the threads ----------------------------------------------------------------------------------------------------------------------------

void Acoustics::world(std::shared_ptr<const Scene> scene) {
  next_scene_ = std::move(scene), new_scene_ = true;
  try_hand_over();
}
void Acoustics::things(std::shared_ptr<const Things> things) {
  next_things_ = std::move(things), new_things_ = true;
  try_hand_over();
}
void Acoustics::settings(const AcousticSettings& settings) {
  next_settings_ = settings, new_settings_ = true;
  try_hand_over();
}
void Acoustics::try_hand_over() {
  if (const std::unique_lock lock(mutex_, std::try_to_lock); lock) hand_over();
}
void Acoustics::hand_over() {
  if (new_scene_) scene_ = std::move(next_scene_), field_.reset(), new_scene_ = false;
  if (new_things_) things_ = std::move(next_things_), new_things_ = false;
  if (new_settings_) settings_ = next_settings_, new_settings_ = false;
}

void Acoustics::ask(V3 listener, const std::vector<SourceQuery>& sources) {
  const std::unique_lock lock(mutex_, std::try_to_lock);
  if (!lock) return;
  hand_over();
  listener_ = listener;
  asked_ = sources;
  for (Source& s : waiting_) arrived_.push_back(std::move(s));
  waiting_.clear();
  known_ = {scene_, things_, field_, answers_, settings_};
}
std::shared_ptr<const Acoustics::Answers> Acoustics::answers() {
  if (const std::unique_lock lock(mutex_, std::try_to_lock); lock) known_.answers = answers_;
  return known_.answers;
}
SoundAnswer Acoustics::begin(V3 listener, const SourceQuery& source) {
  static const Field nowhere{};
  Source s;
  s.query = source;
  s.random.state = 0x9e3779b97f4a7c15ull * (source.serial * 2ull + 1);
  const World world(known_.scene, known_.things);
  unsigned rays = 0;
  solve(s, world, listener, known_.field ? *known_.field : nowhere, known_.settings, effort(known_.settings.quality, true), 0, rays);
  s.fresh = false;
  const SoundAnswer answer = s.answer;
  waiting_.push_back(std::move(s));
  if (waiting_.size() > 512) waiting_.clear();  // (nobody took them for a long time: they would be forgotten sounds)
  return answer;
}

bool Acoustics::round(float seconds) {
  const auto start = std::chrono::steady_clock::now();
  std::shared_ptr<const Scene> scene;
  std::shared_ptr<const Things> things;
  std::shared_ptr<const Field> field;
  AcousticSettings settings;
  std::vector<SourceQuery> asked;
  std::vector<Source> arrived;
  V3 listener;
  {
    const std::scoped_lock lock(mutex_);
    scene = scene_, things = things_, field = field_, settings = settings_, listener = listener_;
    asked = asked_;
    arrived.swap(arrived_);
  }
  const World world(scene, things);
  // Who is still heard, and what is new.
  std::erase_if(sources_, [&](const Source& s) { return std::ranges::none_of(asked, [&](const SourceQuery& q) { return q.serial == s.query.serial; }); });
  for (const SourceQuery& q : asked) {
    auto known = std::ranges::find_if(sources_, [&](const Source& s) { return s.query.serial == q.serial; });
    if (known == sources_.end()) {
      auto came = std::ranges::find_if(arrived, [&](const Source& s) { return s.query.serial == q.serial; });
      if (came != arrived.end()) sources_.push_back(std::move(*came));
      else {
        sources_.emplace_back();
        sources_.back().random.state = 0x9e3779b97f4a7c15ull * (q.serial * 2ull + 1);
      }
      known = std::prev(sources_.end());
    }
    known->query = q;
  }

  unsigned rays = 0;
  since_walk_ += seconds;
  const Effort work = effort(settings.quality, false);
  if (scene) {
    // The place is walked while something sounds; else only when the listener has gone on, so that the next sound knows where it is.
    const bool moved = !field || (listener - walked_from_).length() > 32;
    nowhere_ = true;  // (should the map go, that is to be told once)
    if (!sources_.empty() || (moved && since_walk_ > .3f)) {
      field = walk(world, listener, work.paths, since_walk_, rays);
      since_walk_ = 0;
    } else return false;
  } else {
    field.reset();
    room_ = {};
    room_.side.fill(1.0f / kSides);
    walked_ = false;
    if (sources_.empty() && !nowhere_) return false;
    nowhere_ = false;
  }

  static const Field nowhere{};
  auto out = std::make_shared<Answers>();
  for (Source& s : sources_) {
    solve(s, world, listener, field ? *field : nowhere, settings, work, seconds, rays);
    s.fresh = false;
    out->sounds.emplace_back(s.query.serial, s.answer);
  }
  std::ranges::sort(out->sounds, {}, [](const auto& p) { return p.first; });
  if (!numbers(room_)) start_over(), field.reset(), out->sounds.clear();  // (such a number would stay for the rest of the map)
  out->room = room_;
  // A map's halls stand empty: nobody expects the eight seconds a bare steel hangar would really ring.
  for (float& ring : out->room.decay.v) ring /= 1 + ring / 12;
  out->rounds = ++rounds_;
  out->rays = rays;
  out->milliseconds = std::chrono::duration<float, std::milli>(std::chrono::steady_clock::now() - start).count();
  const std::scoped_lock lock(mutex_);
  if (scene_ == scene) field_ = field;
  answers_ = std::move(out);
  return true;
}

// ---- the place --------------------------------------------------------------------------------------------------------------------------------------

void Acoustics::note(std::vector<Mirror>& mirrors, V3 n, float d, Matter matter, float weight, std::size_t most) {
  const auto q = [](float v, float by) { return static_cast<std::uint32_t>(static_cast<std::int32_t>(std::lround(v * by))); };
  // (a little beside the middle: walls stand on whole numbers, and those must not fall between two)
  std::uint32_t id = q(n.x, 200) * 73856093u ^ q(n.y, 200) * 19349663u ^ q(n.z, 200) * 83492791u ^ q(d + .38f, .5f) * 2654435761u;
  if (!id) id = 1;
  for (Mirror& m : mirrors)
    if (m.id == id) {
      m.weight = std::min(m.weight + weight, 60.0f);
      return;
    }
  if (mirrors.size() >= most) {
    const auto least = std::ranges::min_element(mirrors, {}, &Mirror::weight);
    if (least->weight > weight) return;
    *least = {n, d, matter, id, weight};
    return;
  }
  mirrors.push_back({n, d, matter, id, weight});
}

std::shared_ptr<const Acoustics::Field> Acoustics::walk(const World& world, V3 listener, int paths, float seconds, unsigned& rays) {
  auto field = std::make_shared<Field>();
  field->listener = listener;
  field->paths = paths;
  field->vertices.reserve(static_cast<std::size_t>(paths) * kDeep);
  field->open.reserve(static_cast<std::size_t>(paths));
  // The even directions, turned another way each time.
  V3 z = walker_.direction(), x, y;
  base(z, x, y);
  const float roll = 2 * kPi * walker_.real();
  const V3 x2 = x * std::cos(roll) + y * std::sin(roll);
  y = z.cross(x2), x = x2;

  std::array<float, static_cast<std::size_t>(kBands) * kBins> heard{};
  std::array<float, kSides> side{};
  std::vector<std::size_t> last;  // vertices that stand for all that follow
  Bands stays, met;
  int gone = 0;
  constexpr float kLate = .08f * kUnitsPerSecond, kEnd = kBin * kBins;
  for (int i = 0; i < paths; ++i) {
    const V3 even = spread(i, paths), start = x * even.x + y * even.y + z * even.z;
    V3 at = listener, way = start;
    Bands power = Bands::all(1);
    float length = 0, late = 0;
    bool alive = true;
    int n = 0;
    for (; n < kFollowed; ++n) {
      Hit hit;
      ++rays;
      const bool any = world.hit(at, way, kReach, hit) && hit.matter != Matter::sky;
      if (n == 0) field->open.push_back(at + way * ((any ? hit.t : 1200.0f) * (.15f + .8f * walker_.real())));
      if (!any) {
        met = met + power;
        alive = false;
        break;
      }
      const float to = length + hit.t;
      // While it is under way to a surface the path keeps what it has.
      for (int b = std::max(0, static_cast<int>(std::ceil(length / kBin - .5f))); b < kBins && (static_cast<float>(b) + .5f) * kBin < to; ++b)
        for (int c = 0; c < kBands; ++c) heard[static_cast<std::size_t>(c * kBins + b)] += power[c];
      if (length < kLate && to >= kLate) late = (power[0] + power[1] + power[2]) / 3;
      length = to;
      met = met + power;
      power = power * kept(hit.matter);
      stays = stays + power;
      const V3 point = at + way * hit.t + hit.normal * .5f;
      if (n < kDeep) {
        if (n == kDeep - 1) last.push_back(field->vertices.size());
        field->vertices.push_back({point, hit.normal, power, length});
      }
      if (hit.flat && n < 2 && !hit.thing) note(mirrors_, hit.normal, hit.normal.dot(point) - .5f, hit.matter, n == 0 ? 1.0f : .5f, 40);
      if (length > kEnd || power.most() < 1e-4f) break;
      at = point;
      if (walker_.real() < material(hit.matter).scatters) {
        // anywhere, by Lambert's cosine
        V3 u, v;
        base(hit.normal, u, v);
        const float r = std::sqrt(walker_.real()), a = 2 * kPi * walker_.real();
        way = unit(u * (r * std::cos(a)) + v * (r * std::sin(a)) + hit.normal * std::sqrt(std::max(1 - r * r, 0.0f)));
      } else way = unit(way - hit.normal * (2 * way.dot(hit.normal)));
    }
    if (n == kFollowed && length > 0) {
      // Not followed to its end: it goes on losing as it has so far.
      const float longer = kBin * static_cast<float>(kFollowed) / length;
      Bands share;
      for (int c = 0; c < kBands; ++c) share[c] = std::pow(power[c], longer / static_cast<float>(kFollowed));
      for (int b = std::max(0, static_cast<int>(std::ceil(length / kBin - .5f))); b < kBins; ++b)
        for (int c = 0; c < kBands; ++c) heard[static_cast<std::size_t>(c * kBins + b)] += power[c] *= share[c];
    }
    if (!alive && length < kLate) ++gone;
    if (late > 0) {
      const Pan pan = pan_to_sides(start);
      for (int k = 0; k < 3; ++k) side[static_cast<std::size_t>(pan.side[k])] += late * pan.gain[k] * pan.gain[k];
    }
  }
  // The eighth reflection answers for all after it: each keeps the same share again.
  for (int b = 0; b < kBands; ++b) field->onward[b] = met[b] > 0 ? std::clamp(stays[b] / met[b], 0.0f, .975f) : 0.0f;
  for (const std::size_t v : last)
    for (int b = 0; b < kBands; ++b) field->vertices[v].power[b] /= 1 - field->onward[b];

  // Slowly, as one walks; at once after a jump.
  const bool jump = !walked_ || (listener - walked_from_).length() > 500;
  walked_ = true;
  walked_from_ = listener;
  const float k = jump ? 1 : step(seconds, .35f);
  if (jump) mirrors_.erase(std::remove_if(mirrors_.begin(), mirrors_.end(), [](const Mirror& m) { return m.weight < 1; }), mirrors_.end());
  for (std::size_t i = 0; i < decay_.size(); ++i) glide(decay_[i], heard[i] / static_cast<float>(paths), k);
  float sum = 0;
  for (const float s : side) sum += s;
  for (std::size_t s = 0; s < kSides; ++s) glide(side_[s], sum > 0 ? side[s] / sum : 1.0f / kSides, k);
  sum = 0;
  for (const float s : side_) sum += s;
  for (std::size_t s = 0; s < kSides; ++s) room_.side[s] = side_[s] / std::max(sum, 1e-6f);
  glide(room_.open, static_cast<float>(gone) / static_cast<float>(paths), k);

  constexpr float kAirDecay[kBands] = {.001f, .007f, .10f};  // dB a metre
  for (int b = 0; b < kBands; ++b) {
    const float* const e = decay_.data() + b * kBins;
    constexpr int kFirst = 1;
    float seconds_to_60 = .12f;
    if (e[kFirst] > .004f) {
      // A straight line through the first 25 dB, as decays are measured.
      const float floor = std::max(e[kFirst] * .0032f, 1.5f / static_cast<float>(paths) * .25f);
      double n = 0, st = 0, sy = 0, stt = 0, sty = 0;
      for (int i = kFirst; i < kBins && e[i] > floor; ++i) {
        const double t = (i + .5) * .025, v = std::log(static_cast<double>(e[i]));
        n += 1, st += t, sy += v, stt += t * t, sty += t * v;
      }
      if (n >= 3) {
        const double slope = (n * sty - st * sy) / (n * stt - st * st);
        seconds_to_60 = slope < -.5 ? static_cast<float>(-13.8155 / slope) : 20.0f;
      } else if (e[kFirst + 1] > 1e-6f) seconds_to_60 = 13.8155f * .025f / std::max(std::log(e[kFirst] / e[kFirst + 1]), .1f);
    }
    // Under the sky what is still under way is on its way out, and nobody hears it.
    const float outside = std::clamp((room_.open - .6f) / .35f, 0.0f, 1.0f);
    seconds_to_60 += (std::min(seconds_to_60, .2f) - seconds_to_60) * outside;
    const float with_air = 1 / (1 / std::clamp(seconds_to_60, .08f, 20.0f) + kAirDecay[b] * kSpeedOfSound / 60);
    room_.decay[b] = jump ? with_air : std::exp(std::log(room_.decay[b]) + (std::log(with_air) - std::log(room_.decay[b])) * k);
  }
  room_.known = true;

  echoes(world, listener, *field, jump ? 10.0f : seconds, rays);
  field->mirrors = mirrors_;
  for (const Source& s : sources_)
    for (int c = 0; c < s.bend.count && field->doors.size() < 24; ++c) field->doors.push_back(s.bend.at[c]);
  for (Mirror& m : mirrors_) m.weight *= std::exp(-seconds / 1.5f);
  std::erase_if(mirrors_, [](const Mirror& m) { return m.weight < .2f; });
  return field;
}

// Walls far enough away to answer on their own: the foot of the perpendicular from the listener has to be on them, and in sight.
void Acoustics::echoes(const World& world, V3 listener, Field& field, float seconds, unsigned& rays) {
  constexpr float kFarthest = 60000 / kSamplesPerUnit / 2;
  for (Found& f : echoes_) ++f.missed;
  float ways = 0, weights = 0;
  for (const Mirror& m : mirrors_) {
    const float away = m.n.dot(listener) - m.d;
    if (away * 2 < kLongest || away > kFarthest) continue;
    Hit hit;
    ++rays;
    if (!world.hit(listener, -m.n, away + 4, hit) || std::abs(hit.t - away) > 4 || hit.normal.dot(m.n) < .98f) continue;
    const float way = away * 2, metres = way * kMetres;
    Reflection r{m.id, -m.n, way * kSamplesPerUnit, mirrored(m.matter)};
    ways += metres, weights += 1;
    auto known = std::ranges::find_if(echoes_, [&](const Found& f) { return f.reflection.id == m.id; });
    if (known == echoes_.end()) {
      echoes_.push_back({r, 0});
      echoes_.back().reflection.gain = {};
      known = std::prev(echoes_.end());
    }
    const Bands was = known->reflection.gain;
    known->reflection = r;
    known->reflection.gain = was;
    glide(known->reflection.gain, r.gain, step(seconds, .2f));
    known->missed = 0;
  }
  field.echo_way = weights > 0 ? ways / weights : 80;
  for (Found& f : echoes_)
    if (f.missed) glide(f.reflection.gain, {}, step(seconds, .15f));
  std::erase_if(echoes_, [](const Found& f) { return f.missed && f.reflection.gain.most() < .01f; });
  std::ranges::sort(echoes_, std::greater{}, [](const Found& f) { return f.reflection.gain.most() / f.reflection.delay; });
  room_.echoes = static_cast<int>(std::min<std::size_t>(echoes_.size(), kEchoes));
  for (int i = 0; i < room_.echoes; ++i) {
    Reflection r = echoes_[static_cast<std::size_t>(i)].reflection;
    const float metres = r.delay / kSamplesPerUnit * kMetres;
    for (int b = 0; b < kBands; ++b) r.gain[b] *= std::pow(field.echo_way / metres, .8f) * from_db(-(b == 2 ? .10f : b == 1 ? .007f : .001f) * metres);
    room_.echo[static_cast<std::size_t>(i)] = r;
  }
}

// ---- a sound ----------------------------------------------------------------------------------------------------------------------------------------

void Acoustics::settle(Source& s, const World& world, V3 listener, unsigned& rays) {
  const V3 p = s.query.position;
  if (s.settled && (p - s.settled_at).length() < 2 && (!s.inside || (listener - s.settled_for).length() < 32)) return;
  s.settled = true;
  s.settled_at = s.place = p;
  s.settled_for = listener;
  const unsigned thing = s.query.thing;
  s.inside = world.inside(p);
  if (s.inside) {
    // It sits in a wall, as many sounds of a map do: heard from where the wall ends towards the listener.
    Crossing c[16];
    const V3 to = p - listener;
    const float distance = to.length();
    ++rays;
    const int n = world.between(listener, p, c, 16, thing);
    if (n && c[n - 1].to > distance - 1) s.place = listener + to * (std::max(c[n - 1].from - 1, 0.0f) / std::max(distance, 1e-3f));
  }
  // Feet, crates and shells lie on the floor: a hand's breadth up.
  Hit hit;
  ++rays;
  if (world.hit(s.place + V3{0, 0, .5f}, {0, 0, -1}, 7, hit, thing)) s.place.z += 7 - hit.t;
  const float radius = std::clamp(s.query.radius, 4.0f, 48.0f);
  for (int i = 0; i < 16; ++i) {
    const V3 o = spread(i, 16) * radius;
    ++rays;
    s.ball[i] = world.clear(s.place, s.place + o, thing) ? o : V3{};
  }
}

void Acoustics::bend(Source& s, const World& world, V3 listener, const Field& field, int search, unsigned& rays) {
  const unsigned thing = s.query.thing;
  const V3 end = s.place;
  const auto open = [&](V3 a, V3 b) {
    ++rays;
    return world.clear(a, b, thing);
  };
  const auto length = [&](const Bend& b) {
    return b.count == 1 ? (b.at[0] - listener).length() + (end - b.at[0]).length()
                        : (b.at[0] - listener).length() + (b.at[1] - b.at[0]).length() + (end - b.at[1]).length();
  };
  const auto goes = [&](const Bend& b) {
    return open(listener, b.at[0]) && (b.count == 1 ? open(b.at[0], end) : open(b.at[0], b.at[1]) && open(b.at[1], end));
  };
  Bend& best = s.bend;
  if (best.count) {
    if (goes(best)) best.length = length(best);
    else {
      // The way is known, somebody moved: it goes on a little beside it.
      const Bend old = best;
      best = {};
      for (int i = 0; i < 8; ++i) {
        Bend b = old;
        for (int c = 0; c < b.count; ++c) b.at[c] = b.at[c] + s.random.direction() * (3.0f + 40 * s.random.real() * s.random.real());
        b.length = length(b);
        if ((!best.count || b.length < best.length) && goes(b)) best = b;
      }
    }
  }
  // What the source sees: three new points a round, the oldest go.
  for (int i = 0; i < 3; ++i) {
    const V3 d = s.random.direction();
    Hit hit;
    ++rays;
    const bool any = world.hit(end, d, 1500, hit, thing);
    if (any && hit.flat && !hit.thing) note(s.mirrors, hit.normal, hit.normal.dot(end + d * hit.t), hit.matter, 1, 10);
    const V3 p = end + d * ((any ? hit.t : 1500.0f) * (.15f + .8f * s.random.real()));
    if (s.open.size() >= 12) s.open.erase(s.open.begin());
    s.open.push_back(p);
  }
  if (const int doors = static_cast<int>(field.doors.size()), points = static_cast<int>(field.open.size()); points > 0)
    for (int i = 0; i < search; ++i) {
      const V3 p = i < doors ? field.doors[static_cast<std::size_t>(i)] : field.open[static_cast<std::size_t>(s.random.below(points))];
      Bend b{1, {p, {}}, 0};
      b.length = length(b);
      if (best.count && b.length >= best.length) continue;
      if (open(p, end)) {
        if (open(listener, p)) best = b;
        continue;
      }
      b.count = 2;
      b.at[1] = s.open[static_cast<std::size_t>(s.random.below(static_cast<int>(s.open.size())))];
      b.length = length(b);
      if (best.count && b.length >= best.length) continue;
      if (open(p, b.at[1]) && open(listener, p)) best = b;
    }
  // Pulled tight like a string: each corner as far towards the line between its neighbours as the open allows.
  if (!best.count) return;
  for (int sweep = 0; sweep < 2; ++sweep) {
    if (best.count == 2 && open(listener, best.at[1])) best.at[0] = best.at[1], best.count = 1;
    else if (best.count == 2 && open(best.at[0], end)) best.count = 1;
    for (int c = 0; c < best.count; ++c) {
      const V3 a = c == 0 ? listener : best.at[0], b = c + 1 < best.count ? best.at[1] : end, line = b - a;
      const float t = std::clamp((best.at[c] - a).dot(line) / std::max(line.dot(line), 1e-6f), 0.0f, 1.0f);
      const V3 foot = a + line * t;
      for (float pull = 1; pull > .05f; pull *= .5f) {
        const V3 p = mix(best.at[c], foot, pull);
        if (!open(a, p) || !open(p, b)) continue;
        best.at[c] = p;
        break;
      }
      // Along a wall it cannot be pulled straight: a little beside it, whenever that is shorter.
      for (int i = 0; i < 4; ++i) {
        const float reach = s.random.real();
        const V3 p = best.at[c] + s.random.direction() * (1 + 40 * reach * reach);
        if ((p - a).length() + (b - p).length() < (best.at[c] - a).length() + (b - best.at[c]).length() && open(a, p) && open(p, b)) best.at[c] = p;
      }
    }
  }
  best.length = length(best);
}

void Acoustics::mirrors(Source& s, const World& world, V3 listener, const Field& field, const Effort& effort, float room, float seconds, unsigned& rays) {
  const V3 end = s.query.own ? listener : s.place;
  const float distance = (end - listener).length(), here = std::max(distance, kNear);
  const unsigned thing = s.query.thing;
  struct Try {
    const Mirror* mirror;
    V3 image;
    float path, guess;
  };
  std::vector<Try> tries;
  tries.reserve(field.mirrors.size() + s.mirrors.size());
  for (const std::vector<Mirror>* list : {&field.mirrors, static_cast<const std::vector<Mirror>*>(&s.mirrors)})
    for (const Mirror& m : *list) {
      const float a = m.n.dot(listener) - m.d, b = m.n.dot(end) - m.d;
      if (a < 2 || b < 1) continue;
      if (list == &s.mirrors && std::ranges::any_of(field.mirrors, [&](const Mirror& o) { return o.id == m.id; })) continue;
      const V3 image = end - m.n * (2 * b);
      const float path = (image - listener).length();
      if (path - distance > kLongest) continue;
      tries.push_back({&m, image, path, over(s.query.multiplier, here, path) * mirrored(m.matter)[1]});
    }
  std::ranges::sort(tries, std::greater{}, &Try::guess);
  for (Found& f : s.found) ++f.missed;
  const float k = s.fresh ? 1 : step(seconds, .08f);
  const auto keep = [&](unsigned id, V3 image, float path, const Bands& gain) {
    auto known = std::ranges::find_if(s.found, [&](const Found& f) { return f.reflection.id == id; });
    if (known == s.found.end()) {
      s.found.push_back({{id, {}, 0, {}}, 0});
      known = std::prev(s.found.end());
    }
    Reflection& r = known->reflection;
    r.direction = unit(image - listener);
    r.delay = (path - distance) * kSamplesPerUnit;
    glide(r.gain, gain, k);
    known->missed = 0;
  };
  // On its way the sound meets the surface where the mirror says, and from there the source is in sight.
  const auto lands = [&](V3 from, V3 image, const Mirror& m, V3& at) {
    const V3 way = image - from;
    const float whole = way.length(), a = m.n.dot(from) - m.d, b = m.d - m.n.dot(image);
    if (a <= 0 || b <= 0) return false;
    const float t = whole * a / (a + b);
    const V3 d = way * (1 / whole);
    Hit hit;
    ++rays;
    if (!world.hit(from, d, t + 3, hit, thing) || std::abs(hit.t - t) > 3 || hit.normal.dot(m.n) < .98f) return false;
    at = from + d * hit.t + hit.normal * .5f;
    return true;
  };
  int left = effort.mirrors, good = 0;
  std::array<const Try*, 6> first{};
  int firsts = 0;
  for (const Try& t : tries) {
    if (left-- <= 0 || good >= kEarly) break;
    V3 at;
    if (firsts < 6) first[static_cast<std::size_t>(firsts++)] = &t;
    if (!lands(listener, t.image, *t.mirror, at)) continue;
    ++rays;
    if (!world.clear(at, end, thing)) continue;
    ++good;
    keep(t.mirror->id, t.image, t.path, mirrored(t.mirror->matter) * (over(s.query.multiplier, here, t.path) * room));
  }
  // Twice mirrored: the source on one, its image on another.
  left = effort.twice;
  for (int i = 0; i < firsts && left > 0; ++i)
    for (int j = 0; j < firsts && left > 0; ++j) {
      if (i == j) continue;
      const Mirror &a = *first[static_cast<std::size_t>(i)]->mirror, &b = *first[static_cast<std::size_t>(j)]->mirror;
      const V3 one = first[static_cast<std::size_t>(i)]->image;
      const float before = b.n.dot(one) - b.d;
      if (before < 1) continue;
      const V3 two = one - b.n * (2 * before);
      const float path = (two - listener).length();
      if (path - distance > kLongest) continue;
      --left;
      V3 at, then;
      if (!lands(listener, two, b, at) || !lands(at, one, a, then)) continue;
      ++rays;
      if (!world.clear(then, end, thing)) continue;
      keep(a.id * 31 ^ b.id, two, path, mirrored(a.matter) * mirrored(b.matter) * (over(s.query.multiplier, here, path) * room));
    }
  for (Found& f : s.found)
    if (f.missed > 1) glide(f.reflection.gain, {}, step(seconds, .06f));
  std::erase_if(s.found, [](const Found& f) { return f.missed > 1 && f.reflection.gain.most() < .004f; });
  std::ranges::sort(s.found, std::greater{}, [](const Found& f) { return f.reflection.gain.most(); });
  if (s.found.size() > 24) s.found.resize(24);
  s.answer.early = static_cast<int>(std::min<std::size_t>(s.found.size(), kEarly));
  float together = 0;
  for (int i = 0; i < s.answer.early; ++i) together += s.found[static_cast<std::size_t>(i)].reflection.gain[1] * s.found[static_cast<std::size_t>(i)].reflection.gain[1];
  const float share = together > kEarlyMost * room * room ? std::sqrt(kEarlyMost / together) * room : 1.0f;
  for (int i = 0; i < s.answer.early; ++i) {
    Reflection& r = s.answer.reflection[static_cast<std::size_t>(i)] = s.found[static_cast<std::size_t>(i)].reflection;
    r.gain = r.gain * share;
  }
}

void Acoustics::solve(Source& s, const World& world, V3 listener, const Field& field, const AcousticSettings& settings, const Effort& effort, float seconds,
                      unsigned& rays) {
  SoundAnswer& a = s.answer;
  if (world.empty()) {
    a = {};
    return;
  }
  const unsigned thing = s.query.thing;
  const float multiplier = s.query.multiplier;
  if (s.query.own) {
    s.place = listener;
    a.direct = Bands::all(1);
    a.bent = {};
    s.seen = 1;
  } else {
    settle(s, world, listener, rays);
    const float distance = (s.place - listener).length();
    const float k = s.fresh ? 1 : step(seconds, .07f);
    // In sight?
    int clear = 0;
    const int turn = s.random.below(16);
    for (int i = 0; i < effort.seen; ++i) {
      ++rays;
      clear += world.clear(listener, s.place + s.ball[(turn + i * 5) & 15], thing);
    }
    glide(s.seen, static_cast<float>(clear) / static_cast<float>(effort.seen), k);
    if (s.seen > .99f && clear == effort.seen) s.seen = 1;
    const float walls = std::max(settings.walls, 0.0f);
    if (s.seen < 1 && walls > 0) {
      Crossing c[12];
      ++rays;
      const int n = world.between(listener, s.place, c, 12, thing);
      Bands loss;
      for (int i = 0; i < n; ++i) loss = loss + loss_through(c[i].matter, (c[i].to - c[i].from) * kMetres);
      Bands through;
      for (int b = 0; b < kBands; ++b) through[b] = from_db(-std::min(loss[b] * kWallShare * walls, 70.0f));
      glide(s.wall, through, k);
      bend(s, world, listener, field, s.bend.count ? effort.better : effort.search, rays);
    }
    for (int b = 0; b < kBands; ++b) a.direct[b] = walls > 0 ? s.seen + (1 - s.seen) * s.wall[b] : 1.0f;
    Bands bent;
    if (s.seen < 1 && walls > 0 && s.bend.count) {
      const float more = std::max(s.bend.length - distance, 0.0f) * kMetres;
      const float longer = over(multiplier, distance, s.bend.length) * (1 - s.seen);
      for (int b = 0; b < kBands; ++b) {
        const float screen = 10 * std::log10(3 + 20 * 2 * more * kBandCentre[b] / kSpeedOfSound);
        bent[b] = from_db(-std::min(screen, 45.0f) * kEdgeShare * std::min(walls, 1.5f)) * longer;
      }
      a.bent_direction = unit(s.bend.at[0] - listener);
      a.bent_delay = std::min(more / kMetres * kSamplesPerUnit, 6000.0f);
    }
    glide(a.bent, bent, k);
  }
  a.seen = s.seen;

  const float room = std::max(settings.room, 0.0f);
  if (room <= 0 || field.vertices.empty()) {
    a.early = 0, a.late = {}, a.echo = 0;
    s.found.clear();
    s.late = s.whole = {};
    return;
  }
  mirrors(s, world, listener, field, effort, room, seconds, rays);

  // The light of the source on where the paths have been, as far as it comes later than the reflections above.
  const float distance = std::max((s.place - listener).length(), kNear);
  const int count = static_cast<int>(field.vertices.size());
  Bands sum, whole;
  for (int i = 0; i < effort.tail; ++i) {
    const Vertex& v = field.vertices[static_cast<std::size_t>(s.random.below(count))];
    const V3 to = s.place - v.point;
    const float r = std::max(to.length(), 1e-3f), cosine = v.normal.dot(to) / r;
    if (cosine <= 0 || v.way + r - distance < .03f * kUnitsPerSecond) continue;
    const float floor = std::max(r, 1 / kMetres);
    const Bands light = v.power * (cosine * distance * distance / (floor * floor));
    whole = whole + light;
    ++rays;
    if (world.clear(v.point, s.place, thing)) sum = sum + light;
  }
  const float each = 4.0f / static_cast<float>(field.paths) * static_cast<float>(count) / static_cast<float>(effort.tail), k = s.fresh ? 1 : step(seconds, .3f);
  glide(s.late, sum * each, k);
  glide(s.whole, whole * each, k);
  const float level = level_of(multiplier);
  for (int b = 0; b < kBands; ++b) a.late[b] = ringing(level, s.whole[b], s.late[b] / std::max(s.whole[b], 1e-6f), b) * room;
  const float reach = field.echo_way / kMetres;
  a.echo = over(multiplier, distance, reach) * room * std::clamp(1.5f - distance / std::max(reach * .5f, 1.0f), 0.0f, 1.0f);
}

}  // namespace nl::audio
