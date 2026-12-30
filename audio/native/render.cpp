#include "render.h"

#include "loudness.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace nl::audio {
namespace {

constexpr float kPi = 3.14159265f, kQuiet = 1e-5f;
constexpr float kEarUnits = .0875f / kMetres;          // from the middle of the head to an ear
constexpr float kMeasured = 1.2f / kMetres;            // the heads were measured from this far
constexpr Bands kAir{{.001f, .007f, .10f}};            // dB a metre (ISO 9613-1, 20 degrees, half as damp as it can be)

Bands air(float units) {
  Bands g;
  for (int b = 0; b < kBands; ++b) g[b] = from_db(-kAir[b] * units * kMetres);
  return g;
}
bool quiet(const Bands& g) { return std::max({std::abs(g[0]), std::abs(g[1]), std::abs(g[2])}) < kQuiet; }

// Four neighbours for a delay between samples (Lagrange), as taps behind a whole offset.
void between(float delay, int offset, float* taps, int count) {
  std::memset(taps, 0, static_cast<std::size_t>(count) * sizeof(float));
  const float x = delay - static_cast<float>(offset);
  const int q = std::clamp(static_cast<int>(x), 1, count - 3);
  const float f = std::clamp(x - static_cast<float>(q), 0.0f, 1.0f);
  taps[q - 1] = -f * (f - 1) * (f - 2) / 6;
  taps[q] = (f + 1) * (f - 1) * (f - 2) / 2;
  taps[q + 1] = -(f + 1) * f * (f - 2) / 2;
  taps[q + 2] = (f + 1) * f * (f - 1) / 6;
}

// Butterworth's low-pass of the second order, in the form that keeps still when it is not driven.
struct Split {
  float a1, a2, a3;
  explicit Split(float edge) {
    const float g = std::tan(kPi * edge / kRate), k = 1.41421356f;
    a1 = 1 / (1 + g * (g + k)), a2 = g * a1, a3 = g * a2;
  }
  float low(float x, float* s) const {
    const float v3 = x - s[1], v1 = a1 * s[0] + a2 * v3, v2 = s[1] + a2 * s[0] + a3 * v3;
    s[0] = 2 * v1 - s[0], s[1] = 2 * v2 - s[1];
    return v2;
  }
};

Listener between(const Listener& a, const Listener& b, float t) {
  if (t >= 1 || a == b) return b;
  Listener l;
  l.position = mix(a.position, b.position, t);
  l.ahead = unit(mix(a.ahead, b.ahead, t), b.ahead);
  const V3 left = mix(a.left, b.left, t);
  l.left = unit(left - l.ahead * left.dot(l.ahead), b.left);
  l.up = l.ahead.cross(l.left);
  return l;
}

}  // namespace

Renderer::Renderer() : k_(kernels()), heads_(Heads::ball()), voices_(kVoices) {
  side_.assign(static_cast<std::size_t>(kSides) * (kSideTaps + kMaxBlock), 0.0f);
  room_in_.assign(kMaxBlock + 4, 0.0f);
  for (auto& e : echo_in_) e.assign(kMaxBlock + 4, 0.0f);
  echo_ring_.assign(static_cast<std::size_t>(kBands) * 2 * kEchoRing, 0.0f);
}
void Renderer::heads(std::shared_ptr<const Heads> heads) {
  heads_ = heads ? std::move(heads) : Heads::ball();
  filters_ = false;
}
void Renderer::setup(Output output, int head, float size) {
  size = std::clamp(size, .7f, 1.3f);
  if (output == output_ && head == head_ && size == size_) return;
  output_ = output, head_ = head, size_ = size;
  filters_ = false;
  for (Voice& v : voices_)
    for (Way* w : {&v.straight, &v.bent})
      for (Ear& e : w->ear) e.spread = -1;
}

int Renderer::open() {
  for (int i = 0; i < kVoices; ++i) {
    Voice& v = voices_[static_cast<std::size_t>(i)];
    if (v.state != State::free) continue;
    std::vector<float> ring = std::move(v.ring);
    v = Voice{};
    v.ring = std::move(ring);
    v.ring.assign(static_cast<std::size_t>(kBands) * 2 * kRing, 0.0f);
    v.state = State::open;
    return i;
  }
  return -1;
}
void Renderer::close(int voice) {
  Voice& v = voices_[static_cast<std::size_t>(voice)];
  if (v.state == State::open) v.state = v.fresh ? State::free : State::closing;
}
void Renderer::clear() {
  for (Voice& v : voices_) v.state = State::free;
  tail_.reset();
  std::ranges::fill(side_, 0.0f);
  std::ranges::fill(echo_ring_, 0.0f);
  echo_ = {};
  echo_idle_ = side_idle_ = 1 << 24;
  heard_ = false;
}
int Renderer::active() const {
  return static_cast<int>(std::ranges::count_if(voices_, [](const Voice& v) { return v.state != State::free; }));
}
std::size_t Renderer::bytes() const {
  std::size_t n = voices_.size() * sizeof(Voice) + echo_ring_.size() * 4 + side_.size() * 4 + heads_->bytes();
  for (const Voice& v : voices_) n += v.ring.capacity() * 4;
  return n;
}

void Renderer::begin(int samples) {
  n_ = std::clamp(samples, 0, kMaxBlock);
  for (Voice& v : voices_)
    if (v.state != State::free) {
      v.given = false;
      std::memset(v.in, 0, sizeof(v.in));
    }
}
float* Renderer::input(int voice) { return voices_[static_cast<std::size_t>(voice)].in; }
void Renderer::sound(int voice, const SoundState& state, const SoundAnswer& answer) {
  Voice& v = voices_[static_cast<std::size_t>(voice)];
  v.next = state;
  v.answer = answer;
  v.given = true;
  if (v.fresh) v.now = state, v.had = answer;
}

const float* Renderer::past(const Voice& v, int band, int delay) const {
  return v.ring.data() + static_cast<std::size_t>(band) * 2 * kRing + ((clock_ - static_cast<std::uint32_t>(delay)) & (kRing - 1));
}

void Renderer::split(Voice& v) {
  static const Split low(kBandEdge[0]), high(kBandEdge[1]);
  float* const ring = v.ring.data();
  const std::uint32_t at = clock_ & (kRing - 1);
  float a[2] = {v.low_state[0], v.low_state[1]}, b[2] = {v.high_state[0], v.high_state[1]};
  for (int i = 0; i < n_; ++i) {
    const float x = v.in[i], deep = low.low(x, a), rest = x - deep, middle = high.low(rest, b);
    const std::uint32_t p = (at + static_cast<std::uint32_t>(i)) & (kRing - 1);
    ring[p] = ring[p + kRing] = deep;
    ring[2 * kRing + p] = ring[3 * kRing + p] = middle;
    ring[4 * kRing + p] = ring[5 * kRing + p] = rest - middle;
  }
  std::copy(a, a + 2, v.low_state);
  std::copy(b, b + 2, v.high_state);
}

Renderer::Aim Renderer::aim(const Listener& l, V3 source, float spread) const {
  Aim out;
  const V3 to = local(l, source - l.position);
  out.distance = to.length();
  // Nearer than a hand's breadth there is no side any more.
  const float inside = std::clamp(1 - out.distance / (kEarUnits * 2.5f), 0.0f, 1.0f);
  out.spread = std::max(std::clamp(spread, 0.0f, 1.0f), inside);
  const float r = std::max(out.distance, kEarUnits * 1.7f);
  const V3 place = unit(to) * r;
  for (int e = 0; e < 2; ++e) {
    const V3 ear{0, e == 0 ? kEarUnits : -kEarUnits, 0};
    const V3 way = place - ear;
    out.direction[e] = unit(way);
    // Near the head one ear is much closer than the other. The tables hold what 1.2 m makes of that; the rest is added here.
    const float cosine = unit(place).y * (e == 0 ? 1.0f : -1.0f);
    const float measured = std::sqrt(kMeasured * kMeasured + kEarUnits * kEarUnits - 2 * kMeasured * kEarUnits * cosine);
    out.near[e] = std::clamp(r / way.length() * measured / kMeasured, .4f, 2.2f);
  }
  return out;
}

void Renderer::speakers(V3 d, float spread, float gain[5]) const {
  std::fill(gain, gain + 5, 0.0f);
  const float flat = std::sqrt(d.x * d.x + d.y * d.y), height = std::abs(d.z);
  spread = std::clamp(std::max(spread, height * height), 0.0f, 1.0f);
  const float whole = std::sqrt(kStereoPower);
  if (output_ == Output::stereo) {
    const float side = std::clamp(flat > 1e-4f ? d.y / flat * 1.15f : 0.0f, -1.0f, 1.0f) * (1 - spread);
    const float behind = d.x < 0 ? 1 + .1f * d.x : 1.0f;
    gain[0] = std::cos((1 - side) * kPi / 4) * whole * behind;
    gain[1] = std::sin((1 - side) * kPi / 4) * whole * behind;
    return;
  }
  // Around the listener, between the two loudspeakers next to the direction: front left and right, rear left and right, the middle.
  struct Place {
    int index;
    float angle;
  };
  static constexpr Place quad[4] = {{1, -45}, {0, 45}, {2, 135}, {3, 225}};
  static constexpr Place five[5] = {{1, -30}, {4, 0}, {0, 30}, {2, 110}, {3, 250}};
  const Place* const ring = output_ == Output::quad ? quad : five;
  const int count = output_ == Output::quad ? 4 : 5;
  float angle = std::atan2(d.y, d.x) * 180 / kPi;
  if (angle < ring[0].angle) angle += 360;
  for (int i = 0; i < count; ++i) {
    const float from = ring[i].angle, to = i + 1 < count ? ring[i + 1].angle : ring[0].angle + 360;
    if (angle < from || angle > to) continue;
    const float t = (angle - from) / (to - from) * kPi / 2;
    gain[ring[i].index] = std::cos(t);
    gain[ring[(i + 1) % count].index] = std::sin(t);
    break;
  }
  for (int i = 0; i < 5; ++i) {
    if (count == 4 && i == 4) break;
    gain[i] = std::sqrt((1 - spread) * gain[i] * gain[i] + spread / static_cast<float>(count)) * whole;
  }
}

void Renderer::way(Voice& v, Way& w, const Bands& gain, const Aim& target, int delay, int at, int n, float* const out[5]) {
  if (!w.on) {
    if (quiet(gain)) return;
    std::memset(w.mono, 0, sizeof(w.mono));
    for (Ear& e : w.ear) std::memset(e.past, 0, sizeof(e.past)), e.spread = -1;
    w.on = true;
    w.speaker[0] = -1;
    // A sound that begins, begins with its full strength; a way that opens later comes up from nothing.
    if (v.fresh && at == 0) w.gain = gain;
    else w.gain = Bands{};
    w.delay = delay;
  }
  float* const mono = w.mono + kPast;
  std::memset(mono, 0, static_cast<std::size_t>(n) * sizeof(float));
  const auto from = [&](int late, const Bands& a, const Bands& b) {
    k_.bands(past(v, 0, late) + at, past(v, 1, late) + at, past(v, 2, late) + at, a.v, b.v, mono, n);
  };
  if (delay == w.delay) from(delay, w.gain, gain);
  else {
    from(w.delay, w.gain, Bands{});
    from(delay, Bands{}, gain);
    w.delay = delay;
  }
  w.gain = gain;
  if (output_ == Output::headphones) {
    static const float level = std::sqrt(kStereoPower / 2);
    for (int e = 0; e < 2; ++e) {
      Ear& ear = w.ear[e];
      EarFilter next;
      const bool first = ear.spread < 0;
      const bool still = !first && !ear.behind && target.direction[e].dot(ear.direction) > .999996f && std::abs(target.near[e] - ear.near) < .01f * ear.near &&
                         std::abs(target.spread - ear.spread) < .01f;
      if (!still) {
        heads_->ear(head_, e, target.direction[e], size_, next);
        const float point = (1 - target.spread) * target.near[e] * level;
        for (float& t : next.tap) t *= point;
        next.tap[0] += target.spread * level;
        next.delay *= 1 - target.spread;
        ear.direction = target.direction[e], ear.near = target.near[e], ear.spread = target.spread;
        const float wanted = next.delay;
        if (first) ear.filter = next;
        else next.delay = std::clamp(next.delay, ear.filter.delay - 11, ear.filter.delay + 11);
        ear.behind = next.delay != wanted;
      }
      const EarFilter& to = still ? ear.filter : next;
      const float late0 = kBase + ear.filter.delay, late1 = kBase + to.delay;
      const int offset = static_cast<int>(std::min(late0, late1)) - 1;
      alignas(32) float a[kGlide], b[kGlide];
      between(late0, offset, a, kGlide);
      if (late1 != late0) between(late1, offset, b, kGlide);
      float* const signal = ear.past + kTaps - 1;
      std::memset(signal, 0, static_cast<std::size_t>(n) * sizeof(float));
      k_.fir(mono - offset, a, late1 != late0 ? b : a, kGlide, signal, n);
      k_.fir(signal, ear.filter.tap, to.tap, kTaps, out[e] + at, n);
      if (!still) ear.filter = next;
      std::memmove(ear.past, ear.past + n, (kTaps - 1) * sizeof(float));
    }
  } else {
    float to[5];
    const V3 middle = unit(target.direction[0] + target.direction[1]);
    speakers(middle, target.spread, to);
    if (w.speaker[0] < 0) std::copy(to, to + 5, w.speaker);
    for (int s = 0; s < 5; ++s) {
      if (out[s]) k_.add(mono, w.speaker[s], to[s], out[s] + at, n);
      w.speaker[s] = to[s];
    }
  }
  std::memmove(w.mono, w.mono + n, kPast * sizeof(float));
  if (quiet(gain)) w.on = false;
}

void Renderer::voice(Voice& v, const Listener& from, const Listener& to, float* const out[5]) {
  split(v);
  const auto part = [&](float t, SoundState& s, SoundAnswer& a) {
    s.position = mix(v.now.position, v.next.position, t);
    s.gain = v.now.gain + (v.next.gain - v.now.gain) * t;
    s.spread = v.now.spread + (v.next.spread - v.now.spread) * t;
    for (int b = 0; b < kBands; ++b) {
      a.direct[b] = v.had.direct[b] + (v.answer.direct[b] - v.had.direct[b]) * t;
      a.bent[b] = v.had.bent[b] + (v.answer.bent[b] - v.had.bent[b]) * t;
    }
  };
  if (!v.next.own) {
    for (int at = 0; at < n_;) {
      // (no short crumbs: a last step takes up to one and a half)
      const int n = n_ - at <= kStep * 3 / 2 && n_ - at > kStep ? (n_ - at + 1) / 2 : std::min(kStep, n_ - at);
      const float t = static_cast<float>(at + n) / static_cast<float>(n_);
      SoundState s;
      SoundAnswer a;
      part(t, s, a);
      const Listener l = between(from, to, t);
      const Aim here = aim(l, s.position, s.spread);
      way(v, v.straight, a.direct * air(here.distance) * s.gain, here, 0, at, n, out);
      if (v.bent.on || !quiet(v.answer.bent)) {
        const float glide = 1 - std::exp(-static_cast<float>(n) / (.04f * kRate));
        v.bent.direction = v.bent.on ? unit(mix(v.bent.direction, v.answer.bent_direction, glide), v.answer.bent_direction) : v.answer.bent_direction;
        const float far = here.distance + v.answer.bent_delay / kSamplesPerUnit;
        const int late = std::clamp(static_cast<int>(v.answer.bent_delay + .5f), 0, kRing - kMaxBlock - 1);
        way(v, v.bent, a.bent * air(far) * s.gain, aim(l, l.position + v.bent.direction * std::max(far, 1.0f), s.spread), late, at, n, out);
      }
      at += n;
    }
  }
  bounce(v, to);
  // Into the room: with the network's own level taken out for each band, so that the share the rays asked for is what sounds.
  Bands late = v.answer.late * tail_.level() * v.next.gain;
  if (!quiet(late) || !quiet(v.late)) k_.bands(past(v, 0, 0), past(v, 1, 0), past(v, 2, 0), v.late.v, late.v, room_in_.data(), n_);
  v.late = late;
  const float echo = v.answer.echo * v.next.gain;
  if (echo > kQuiet || v.echo > kQuiet)
    for (int b = 0; b < kBands; ++b) k_.add(past(v, b, 0), v.echo, echo, echo_in_[b].data(), n_);
  v.echo = echo;
}

namespace {
// Reflections by the surface they come from: one that stays keeps its place in the list and glides, one that is new comes up, one that is gone fades.
template <std::size_t N, std::size_t M, class Slot, class Play>
void match(std::array<Slot, N>& slots, const std::array<Reflection, M>& wanted, int count, Play&& play) {
  std::array<bool, M> placed{};
  for (Slot& s : slots) {
    if (!s.id) continue;
    int found = -1;
    for (int i = 0; i < count && found < 0; ++i)
      if (!placed[static_cast<std::size_t>(i)] && wanted[static_cast<std::size_t>(i)].id == s.id) found = i;
    if (found >= 0) placed[static_cast<std::size_t>(found)] = true;
    play(s, found >= 0 ? &wanted[static_cast<std::size_t>(found)] : nullptr, false);
    if (found < 0) s.id = 0;
  }
  for (int i = 0; i < count; ++i) {
    if (placed[static_cast<std::size_t>(i)] || !wanted[static_cast<std::size_t>(i)].id) continue;
    for (Slot& s : slots)
      if (!s.id && quiet(s.gain)) {
        s.id = wanted[static_cast<std::size_t>(i)].id;
        play(s, &wanted[static_cast<std::size_t>(i)], true);
        break;
      }
  }
}
}  // namespace

void Renderer::bounce(Voice& v, const Listener& to) {
  if (v.answer.early == 0 && std::ranges::none_of(v.bounce, [](const Bounce& b) { return b.id != 0; })) return;
  match(v.bounce, v.answer.reflection, v.answer.early, [&](Bounce& s, const Reflection* r, bool fresh) {
    Bands gain;
    std::array<float, kSides> side{};
    int delay = s.delay;
    if (r) {
      gain = r->gain * v.next.gain;
      delay = std::clamp(static_cast<int>(r->delay + .5f), 0, kRing - kMaxBlock - 1);
      const Pan pan = pan_to_sides(local(to, r->direction));
      for (int i = 0; i < 3; ++i) side[static_cast<std::size_t>(pan.side[i])] += pan.gain[i];
    } else side = s.side;
    if (fresh) s.side = side, s.delay = delay, s.gain = v.fresh ? gain : Bands{};
    if (quiet(gain) && quiet(s.gain)) return;
    std::memset(scratch_, 0, static_cast<std::size_t>(n_) * sizeof(float));
    const auto from = [&](int late, const Bands& a, const Bands& b) { k_.bands(past(v, 0, late), past(v, 1, late), past(v, 2, late), a.v, b.v, scratch_, n_); };
    // (a delay that moves by a sample or two is a listener who walks: from the old place to the new within the block)
    if (delay == s.delay) from(delay, s.gain, gain);
    else from(s.delay, s.gain, Bands{}), from(delay, Bands{}, gain);
    for (std::size_t i = 0; i < kSides; ++i)
      if (side[i] > 0 || s.side[i] > 0) k_.add(scratch_, s.side[i], side[i], side_.data() + i * (kSideTaps + kMaxBlock) + kSideTaps - 1, n_);
    s.gain = gain, s.side = side, s.delay = delay;
    side_idle_ = 0;
  });
}

void Renderer::echoes(const Listener& to) {
  float loudest = 0;
  for (const auto& e : echo_in_)
    for (int i = 0; i < n_; ++i) loudest = std::max(loudest, std::abs(e[static_cast<std::size_t>(i)]));
  if (loudest > .05f) echo_idle_ = 0;
  else if (echo_idle_ > kEchoRing) {
    echo_ = {};
    return;
  } else echo_idle_ += n_;
  const std::uint32_t at = clock_ & (kEchoRing - 1);
  const std::uint32_t whole = std::min<std::uint32_t>(static_cast<std::uint32_t>(n_), kEchoRing - at);
  for (std::size_t b = 0; b < kBands; ++b) {
    float* const ring = echo_ring_.data() + b * 2 * kEchoRing;
    for (const std::size_t copy : {std::size_t(0), std::size_t(kEchoRing)}) {
      std::memcpy(ring + copy + at, echo_in_[b].data(), whole * sizeof(float));
      std::memcpy(ring + copy, echo_in_[b].data() + whole, (static_cast<std::uint32_t>(n_) - whole) * sizeof(float));
    }
  }
  const auto from = [&](int band, int late) { return echo_ring_.data() + static_cast<std::size_t>(band) * 2 * kEchoRing + ((clock_ - static_cast<std::uint32_t>(late)) & (kEchoRing - 1)); };
  match(echo_, room_.echo, room_.echoes, [&](Bounce& s, const Reflection* r, bool fresh) {
    const Bands gain = r ? r->gain : Bands{};
    std::array<float, kSides> side{};
    int delay = s.delay;
    if (r) {
      delay = std::clamp(static_cast<int>(r->delay + .5f), 0, kEchoRing - kMaxBlock - 1);
      const Pan pan = pan_to_sides(local(to, r->direction));
      for (int i = 0; i < 3; ++i) side[static_cast<std::size_t>(pan.side[i])] += pan.gain[i];
    } else side = s.side;
    if (fresh) s.side = side, s.delay = delay, s.gain = Bands{};
    if (quiet(gain) && quiet(s.gain)) return;
    std::memset(scratch_, 0, static_cast<std::size_t>(n_) * sizeof(float));
    if (delay == s.delay) k_.bands(from(0, delay), from(1, delay), from(2, delay), s.gain.v, gain.v, scratch_, n_);
    else {
      k_.bands(from(0, s.delay), from(1, s.delay), from(2, s.delay), s.gain.v, Bands{}.v, scratch_, n_);
      k_.bands(from(0, delay), from(1, delay), from(2, delay), Bands{}.v, gain.v, scratch_, n_);
    }
    for (std::size_t i = 0; i < kSides; ++i)
      if (side[i] > 0 || s.side[i] > 0) k_.add(scratch_, s.side[i], side[i], side_.data() + i * (kSideTaps + kMaxBlock) + kSideTaps - 1, n_);
    s.gain = gain, s.side = side, s.delay = delay;
    side_idle_ = 0;
  });
}

void Renderer::aim_sides() {
  filters_ = true;
  static const float level = std::sqrt(kStereoPower / 2);
  for (int s = 0; s < kSides; ++s) {
    for (int e = 0; e < 2; ++e) {
      EarFilter f;
      heads_->ear(head_, e, side_direction(s), size_, f);
      const float late = kBase + f.delay;
      const int offset = static_cast<int>(late) - 1;
      float between_taps[8];
      between(late, offset, between_taps, 8);
      float* const to = side_filter_[s][e];
      std::memset(to, 0, sizeof(side_filter_[s][e]));
      for (int t = 0; t < kTaps; ++t)
        for (int d = 0; d < 8; ++d)
          if (const int at = t + d + offset; at >= 0 && at < kSideTaps) to[at] += f.tap[t] * between_taps[d] * level;
    }
    speakers(side_direction(s), .3f, side_speaker_[s]);
  }
}

void Renderer::sides(float* const out[5]) {
  if (side_idle_ > kSideTaps) return;
  side_idle_ += n_;
  if (!filters_) aim_sides();
  for (int s = 0; s < kSides; ++s) {
    float* const start = side_.data() + static_cast<std::size_t>(s) * (kSideTaps + kMaxBlock);
    float* const signal = start + kSideTaps - 1;
    if (output_ == Output::headphones)
      for (int e = 0; e < 2; ++e) k_.fir(signal, side_filter_[s][e], side_filter_[s][e], kSideTaps, out[e], n_);
    else
      for (int o = 0; o < 5; ++o)
        if (out[o]) k_.add(signal, side_speaker_[s][o], side_speaker_[s][o], out[o], n_);
    std::memmove(start, start + n_, (kSideTaps - 1) * sizeof(float));
    std::memset(signal, 0, static_cast<std::size_t>(n_) * sizeof(float));
  }
}

void Renderer::render(const Listener& listener, float* const out[5]) {
  if (n_ <= 0) return;
  if (!heard_) last_ = listener, heard_ = true;
  // The tail comes from the map's sides; the ears' own twenty turn with the head.
  std::array<float, kSides> share{};
  for (int s = 0; s < kSides; ++s) {
    const float p = room_.side[static_cast<std::size_t>(s)];
    if (p <= 0) continue;
    const Pan pan = pan_to_sides(local(listener, side_direction(s)));
    for (int i = 0; i < 3; ++i) share[static_cast<std::size_t>(pan.side[i])] += p * pan.gain[i] * pan.gain[i];
  }
  tail_.aim(room_.decay, share);

  for (Voice& v : voices_) {
    if (v.state == State::free) continue;
    if (!v.given) {
      // The game gave nothing for this one: it is over, or stands still. What is under way still comes out.
      v.next = v.now, v.answer = v.had;
      v.idle += n_;
      if (v.fresh || (v.state == State::closing && v.idle > kRing)) {
        v.state = State::free;
        continue;
      }
    } else v.idle = 0;
    voice(v, last_, listener, out);
    v.now = v.next, v.had = v.answer, v.fresh = false;
  }
  echoes(listener);
  if (!tail_.silent() || std::ranges::any_of(room_in_, [](float x) { return x != 0; })) {
    float* sides[kSides];
    for (std::size_t s = 0; s < kSides; ++s) sides[s] = side_.data() + s * (kSideTaps + kMaxBlock) + kSideTaps - 1;
    tail_.run(room_in_.data(), n_, sides);
    side_idle_ = 0;
  }
  sides(out);
  std::ranges::fill(room_in_, 0.0f);
  for (auto& e : echo_in_) std::ranges::fill(e, 0.0f);
  last_ = listener;
  clock_ += static_cast<std::uint32_t>(n_);
}

}  // namespace nl::audio
