// The sound itself: loops, resampling, ears, loudness, tail. Everything is measured on what comes out.
#include "nl_test.h"

#include "../kernels.h"
#include "../loudness.h"
#include "../render.h"

#include <cmath>
#include <numbers>
#include <random>

using namespace nl::audio;

namespace {

std::vector<float> noise(int n, unsigned seed = 1, float loud = 8000) {
  std::mt19937 r(seed);
  std::normal_distribution<float> d(0, loud);
  std::vector<float> x(static_cast<std::size_t>(n));
  for (float& v : x) v = d(r);
  return x;
}
float power(const std::vector<float>& x, std::size_t from = 0, std::size_t to = ~std::size_t(0)) {
  double s = 0;
  to = std::min(to, x.size());
  for (std::size_t i = from; i < to; ++i) s += double(x[i]) * x[i];
  return static_cast<float>(s / static_cast<double>(std::max<std::size_t>(to - from, 1)));
}
struct Ears {
  std::vector<float> left, right;
};
// Plays one sound; the place and the answer may change with the block.
template <class Move>
Ears play(Renderer& r, const std::vector<float>& x, Move&& move, unsigned seed = 0, int block = 441) {
  Ears out{std::vector<float>(x.size()), std::vector<float>(x.size())};
  std::mt19937 sizes(seed);
  const int v = r.open();
  for (std::size_t at = 0; at < x.size();) {
    const int n = static_cast<int>(std::min<std::size_t>(seed ? 1 + sizes() % 1020 : static_cast<unsigned>(block), x.size() - at));
    r.begin(n);
    std::copy_n(x.begin() + static_cast<std::ptrdiff_t>(at), n, r.input(v));
    SoundState s;
    s.gain = 1;
    SoundAnswer a;
    Listener l;
    move(static_cast<float>(at + static_cast<std::size_t>(n)) / kRate, s, a, l);
    r.sound(v, s, a);
    float* const to[5] = {out.left.data() + at, out.right.data() + at, nullptr, nullptr, nullptr};
    r.render(l, to);
    at += static_cast<std::size_t>(n);
  }
  r.close(v);
  return out;
}
// By how many samples the right ear is later than the left.
float between(const Ears& e) {
  double best = -1e30, before = 0, after = 0, last = 0;
  int at = 0;
  std::vector<double> c;
  for (int d = -50; d <= 50; ++d) {
    double s = 0;
    for (std::size_t i = 2000; i + 2000 < e.left.size(); ++i) s += double(e.left[i]) * e.right[static_cast<std::size_t>(static_cast<int>(i) + d)];
    c.push_back(s);
    if (s > best) best = s, at = d;
  }
  const auto i = static_cast<std::size_t>(std::clamp(at, -49, 49) + 50);
  before = c[i - 1], after = c[i + 1], last = c[i];
  return static_cast<float>(at) + static_cast<float>(.5 * (before - after) / (before - 2 * last + after));
}
constexpr float kFar = 3 / kMetres;

}  // namespace

TEST_CASE("sound: both builds of the inner loops agree") {
  if (!avx2_kernels()) return;
  const Kernels &a = plain_kernels(), &b = *avx2_kernels();
  const auto in = noise(1600, 3, 1), f = noise(96, 4, .1f), g = noise(96, 5, .1f);
  for (const int n : {1, 7, 33, 256, 1020}) {
    std::vector<float> x(1024), y(1024);
    const float g0[3] = {.1f, .5f, 0}, g1[3] = {.4f, .2f, .9f};
    for (const auto& [k, out] : {std::pair(&a, x.data()), std::pair(&b, y.data())}) {
      k->fir(in.data() + 100, f.data(), f.data(), 96, out, n);
      k->fir(in.data() + 100, f.data(), g.data(), 96, out, n);
      k->add(in.data(), .2f, .7f, out, n);
      k->bands(in.data(), in.data() + 200, in.data() + 400, g0, g1, out, n);
    }
    float most = 0;
    for (int i = 0; i < n; ++i) most = std::max(most, std::abs(x[static_cast<std::size_t>(i)] - y[static_cast<std::size_t>(i)]));
    CHECK(most < 1e-4f);
  }
  CHECK(std::abs(a.dot(in.data(), f.data(), 96) - b.dot(in.data(), f.data(), 96)) < 1e-4f);
}

TEST_CASE("sound: a sound at its own rate goes through as it is, a slower one keeps its tone, however it is cut into pieces") {
  const auto x = noise(4000);
  Resampler whole;
  std::vector<float> y(4000);
  for (int at = 0; at < 4000; at += 1000) whole.run(x.data() + at, 1000, 0, 1, y.data() + at, 1000);
  bool same = true;
  for (std::size_t i = Resampler::kLate; i < 4000; ++i) same = same && y[i] == x[i - Resampler::kLate];
  CHECK(same);

  // 5 kHz at 22.05 kHz and a pitch of 1.13, in the pieces the game makes of it.
  constexpr double rate = 22050, tone = 5000, pitch = 1.13;
  std::vector<float> in(12000), out;
  for (std::size_t i = 0; i < in.size(); ++i) in[i] = static_cast<float>(10000 * std::sin(2 * std::numbers::pi * tone / rate * static_cast<double>(i)));
  Resampler r;
  std::mt19937 sizes(5);
  double place = 0;
  while (place + 1100 < 11000) {
    const int n = 1 + static_cast<int>(sizes() % 510);  // samples at 22 kHz
    const double from = place - std::floor(place);
    const int fresh = static_cast<int>(from + n * pitch);
    out.resize(out.size() + static_cast<std::size_t>(n) * 2);
    r.run(in.data() + static_cast<int>(place), fresh, from, pitch / 2, out.data() + out.size() - static_cast<std::size_t>(n) * 2, n * 2);
    place += n * pitch;
  }
  // Against the pure tone: what is left over is what the resampler added.
  double s = 0, c = 0, rest = 0;
  const std::size_t from = 200, count = out.size() - 400;
  for (std::size_t i = from; i < from + count; ++i) {
    const double p = 2 * std::numbers::pi * tone * pitch / 44100 * static_cast<double>(i);
    s += out[i] * std::sin(p) * 2 / static_cast<double>(count), c += out[i] * std::cos(p) * 2 / static_cast<double>(count);
  }
  for (std::size_t i = from; i < from + count; ++i) {
    const double p = 2 * std::numbers::pi * tone * pitch / 44100 * static_cast<double>(i), d = out[i] - s * std::sin(p) - c * std::cos(p);
    rest += d * d;
  }
  CHECK(std::abs(20 * std::log10(std::hypot(s, c) / 10000)) < .2);
  CHECK(10 * std::log10(rest / static_cast<double>(count) / 5e7) < -55);
}

TEST_CASE("sound: the ears get the head's own difference in time and level, and the game's own loudness") {
  const auto heads = Heads::ball();
  const auto x = noise(12000);
  float mean = 0;
  int count = 0;
  for (int a = 0; a < 360; a += 30) {
    Renderer r;
    r.heads(heads);
    const float turn = static_cast<float>(a) * std::numbers::pi_v<float> / 180;
    const V3 way{std::cos(turn), std::sin(turn), 0};
    const Ears e = play(r, x, [&](float, SoundState& s, SoundAnswer&, Listener&) { s.position = way * kFar; });
    EarFilter left, right;
    heads->ear(0, 0, way, 1, left);
    heads->ear(0, 1, way, 1, right);
    CHECK(std::abs(between(e) - (right.delay - left.delay)) < 1.5f);
    const float l = power(e.left, 1000), q = power(e.right, 1000);
    if (a > 0 && a < 180) CHECK(l > q);
    if (a > 180) CHECK(q > l);
    mean += (l + q) / power(x), ++count;
  }
  // (the ball's filters are not made even over all directions as the measured heads are: within 3 dB)
  CHECK(std::abs(10 * std::log10(mean / static_cast<float>(count) / kStereoPower)) < 3);
}

TEST_CASE("sound: the size of the game's blocks changes nothing, and a flight round the head does not click") {
  // A deep tone: any jump in the filters would stand out in its curve.
  std::vector<float> x(30000);
  for (std::size_t i = 0; i < x.size(); ++i) x[i] = 10000 * std::sin(2 * std::numbers::pi_v<float> * 220 / kRate * static_cast<float>(i));
  const auto still = [](float, SoundState& s, SoundAnswer& a, Listener&) {
    s.position = {60, 90, 20};
    a.early = 1;
    a.reflection[0] = {7, {0, 1, 0}, 900, Bands::all(.3f)};
  };
  Renderer one, other;
  const Ears a = play(one, x, still), b = play(other, x, still, 77);
  float most = 0;
  for (std::size_t i = 0; i < x.size(); ++i) most = std::max(most, std::abs(a.left[i] - b.left[i]));
  CHECK(most < 60);  // of 10,000: the edges of a filter's fade lie elsewhere
  Renderer third;
  const Ears c = play(third, x, [](float t, SoundState& s, SoundAnswer&, Listener&) { s.position = V3{std::cos(t * 9), std::sin(t * 9), .3f * std::sin(t * 5)} * 100; });
  float bend = 0;
  for (std::size_t i = 500; i < x.size(); ++i) bend = std::max(bend, std::abs(c.left[i] - 2 * c.left[i - 1] + c.left[i - 2]));
  CHECK(bend < 40);  // the tone's own is 10,000 * (2 pi 220 / 44100)^2 = 9.8
}

TEST_CASE("sound: a tail has the length and the strength it was asked for, and ends") {
  for (const float seconds : {.4f, 2.0f}) {
    Tail tail;
    std::array<float, kSides> even;
    even.fill(1.0f / kSides);
    tail.aim(Bands::all(seconds), even);
    const Bands level = tail.level();
    constexpr int n = 441;
    std::vector<std::vector<float>> side(kSides, std::vector<float>(n));
    float* sides[kSides];
    std::vector<double> energy;
    const auto x = noise(n * 5, 9, 1000);
    double in = 0;
    for (int b = 0; b < static_cast<int>(seconds * 150) + 60; ++b) {
      std::vector<float> now(n);
      if (b < 5) for (int i = 0; i < n; ++i) now[static_cast<std::size_t>(i)] = x[static_cast<std::size_t>(b * n + i)], in += double(now[static_cast<std::size_t>(i)]) * now[static_cast<std::size_t>(i)];
      for (float& v : now) v *= level[1];
      for (std::size_t s = 0; s < kSides; ++s) std::ranges::fill(side[s], 0.0f), sides[s] = side[s].data();
      tail.aim(Bands::all(seconds), even);
      tail.run(now.data(), n, sides);
      double e = 0;
      for (const auto& s : side) for (const float v : s) e += double(v) * v;
      energy.push_back(e);
    }
    double all = 0;
    for (const double e : energy) all += e;
    CHECK(std::abs(10 * std::log10(all / in)) < 1.5);
    // Schroeder's integral from the end; the time from -5 to -25 dB, three times.
    double left = all, t5 = 0, t25 = 0;
    for (std::size_t b = 0; b < energy.size(); ++b) {
      const double down = 10 * std::log10(left / all);
      if (!t5 && down < -5) t5 = double(b) * .01;
      if (!t25 && down < -25) t25 = double(b) * .01;
      left -= energy[b];
    }
    CHECK(std::abs((t25 - t5) * 3 / seconds - 1) < .12);
  }
}

TEST_CASE("sound: the distance rule is the game's") {
  // 75 dB, as measured in the game (docs/RESEARCH.md): -4.1 dB at 320 units, -7.3 at 400, -20.2 at 1,200.
  const float m = multiplier_of(75);
  CHECK(std::abs(db(game_gain(m, 320)) + 4.1f) < 1.2f);
  CHECK(std::abs(db(game_gain(m, 400)) + 7.3f) < 1.2f);
  CHECK(std::abs(db(game_gain(m, 1200)) + 20.2f) < 1.2f);
  CHECK(std::abs(level_of(m) - 75) < .01f);
}

TEST_CASE("sound: after a leap from one side to the other the ears are as far apart as for a sound that was always there") {
  const auto x = noise(30 * 256);
  const auto from = [&](bool leap) {
    Renderer r;
    r.setup(Output::headphones, 0, 1);
    return play(r, x, [&](float t, SoundState& s, SoundAnswer&, Listener&) { s.position = {0, leap && t < 10 * 256 / kRate - 1e-4f ? kFar : -kFar, 0}; }, 0, 256);
  };
  Ears leapt = from(true), there = from(false);
  // (the end of both, long after the leap)
  double apart = 0, whole = 0;
  for (std::size_t i = x.size() - 1024; i < x.size(); ++i) apart += std::pow(leapt.left[i] - there.left[i], 2), whole += std::pow(there.left[i], 2);
  CHECK(whole > 0 && apart < whole * 1e-4);
}
