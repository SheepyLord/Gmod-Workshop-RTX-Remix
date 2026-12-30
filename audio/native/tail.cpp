#include "tail.h"

#include <emmintrin.h>

#include <algorithm>
#include <cmath>

namespace nl::audio {
namespace {

constexpr int kLength[16] = {887, 1009, 1129, 1277, 1433, 1601, 1777, 1949, 2129, 2311, 2503, 2687, 2879, 3089, 3319, 3571};
constexpr float kMean = 2096.9f;
constexpr int kPassLength[4] = {113, 337, 241, 421};
constexpr float kPassGain = .6f;

// Hadamard's matrix of sixteen, a quarter of it: every line into every other, no power won or lost.
void mix(float* v) {
  __m128 a = _mm_load_ps(v), b = _mm_load_ps(v + 4), c = _mm_load_ps(v + 8), d = _mm_load_ps(v + 12);
  const auto across = [&] {
    const __m128 p = _mm_add_ps(a, b), q = _mm_sub_ps(a, b), r = _mm_add_ps(c, d), s = _mm_sub_ps(c, d);
    a = _mm_add_ps(p, r), b = _mm_add_ps(q, s), c = _mm_sub_ps(p, r), d = _mm_sub_ps(q, s);
  };
  across();
  _MM_TRANSPOSE4_PS(a, b, c, d);
  across();
  const __m128 quarter = _mm_set1_ps(.25f);
  _mm_store_ps(v, _mm_mul_ps(a, quarter));
  _mm_store_ps(v + 4, _mm_mul_ps(b, quarter));
  _mm_store_ps(v + 8, _mm_mul_ps(c, quarter));
  _mm_store_ps(v + 12, _mm_mul_ps(d, quarter));
}

}  // namespace

Tail::Tail() {
  for (int l = 0; l < kLines; ++l) line_[l].assign(static_cast<std::size_t>(kLength[l]), 0.0f);
  for (int p = 0; p < 4; ++p) pass_[p].line.assign(static_cast<std::size_t>(kPassLength[p]), 0.0f);
  side_.fill(1.0f / kSides);
  side_to_ = side_;
  aim(Bands::all(.3f), side_);
}
void Tail::reset() {
  for (auto& l : line_) std::ranges::fill(l, 0.0f);
  for (auto& p : pass_) std::ranges::fill(p.line, 0.0f);
  std::ranges::fill(low_, 0.0f);
  std::ranges::fill(high_, 0.0f);
  fresh_ = true;
  quiet_ = 1 << 24;
}
void Tail::aim(const Bands& decay, const std::array<float, kSides>& side) {
  for (int b = 0; b < kBands; ++b) {
    const float seconds = std::clamp(decay[b], .08f, 12.0f), samples = seconds * kRate;
    for (int l = 0; l < kLines; ++l) to_[b][l] = std::pow(10.0f, -3 * static_cast<float>(kLength[l]) / samples);
    level_[b] = 4 * std::sqrt(1 - std::exp(-13.8155f * kMean / samples));
  }
  longest_ = std::clamp(decay.most(), .08f, 12.0f);
  side_to_ = side;
  if (fresh_) {
    std::copy(&to_[0][0], &to_[0][0] + kBands * kLines, &gain_[0][0]);
    side_ = side_to_;
    fresh_ = false;
  }
}

void Tail::run(const float* in, int n, float* const* sides) {
  if (n <= 0) return;
  float loudest = 0;
  for (int i = 0; i < n; ++i) loudest = std::max(loudest, std::abs(in[i]));
  if (loudest > .01f) quiet_ = 0;
  else if (silent()) {
    std::copy(&to_[0][0], &to_[0][0] + kBands * kLines, &gain_[0][0]);
    side_ = side_to_;
    return;
  } else quiet_ += n;

  constexpr float kPi = 3.14159265f;
  const __m128 low_by = _mm_set1_ps(1 - std::exp(-2 * kPi * kBandEdge[0] / kRate)), high_by = _mm_set1_ps(1 - std::exp(-2 * kPi * kBandEdge[1] / kRate));
  const float step = 1.0f / static_cast<float>(n);
  alignas(16) float change[kBands][kLines];
  for (int b = 0; b < kBands; ++b)
    for (int l = 0; l < kLines; ++l) change[b][l] = (to_[b][l] - gain_[b][l]) * step;
  alignas(16) float out[1024][kLines];
  n = std::min(n, 1024);

  for (int i = 0; i < n; ++i) {
    float x = in[i];
    for (int p = 0; p < 4; ++p) {
      auto& pass = pass_[p];
      float& cell = pass.line[static_cast<std::size_t>(pass.at)];
      const float old = cell, y = old - kPassGain * x;
      cell = x + kPassGain * y;
      x = y;
      if (++pass.at == kPassLength[p]) pass.at = 0;
    }
    alignas(16) float v[kLines];
    for (int l = 0; l < kLines; ++l) v[l] = line_[l][static_cast<std::size_t>(at_[l])];
    for (int g = 0; g < kLines; g += 4) {
      const __m128 s = _mm_load_ps(v + g);
      __m128 low = _mm_load_ps(low_ + g), high = _mm_load_ps(high_ + g);
      low = _mm_add_ps(low, _mm_mul_ps(_mm_sub_ps(s, low), low_by));
      high = _mm_add_ps(high, _mm_mul_ps(_mm_sub_ps(s, high), high_by));
      _mm_store_ps(low_ + g, low);
      _mm_store_ps(high_ + g, high);
      const __m128 gl = _mm_add_ps(_mm_load_ps(gain_[0] + g), _mm_load_ps(change[0] + g));
      const __m128 gm = _mm_add_ps(_mm_load_ps(gain_[1] + g), _mm_load_ps(change[1] + g));
      const __m128 gh = _mm_add_ps(_mm_load_ps(gain_[2] + g), _mm_load_ps(change[2] + g));
      _mm_store_ps(gain_[0] + g, gl);
      _mm_store_ps(gain_[1] + g, gm);
      _mm_store_ps(gain_[2] + g, gh);
      const __m128 y = _mm_add_ps(_mm_mul_ps(gm, s), _mm_add_ps(_mm_mul_ps(_mm_sub_ps(gl, gm), low), _mm_mul_ps(_mm_sub_ps(gh, gm), _mm_sub_ps(s, high))));
      _mm_store_ps(out[i] + g, s);  // (heard before the loss of this round: so the sum of all rounds is what level_ reckons)
      _mm_store_ps(v + g, y);
    }
    mix(v);
    const float share = x * .25f;
    for (int l = 0; l < kLines; ++l) {
      // (signs that no line of the matrix has, so that the input does not leave through one door)
      line_[l][static_cast<std::size_t>(at_[l])] = v[l] + ((l * 7 + l / 3) & 1 ? -share : share);
      if (++at_[l] == kLength[l]) at_[l] = 0;
    }
  }
  std::copy(&to_[0][0], &to_[0][0] + kBands * kLines, &gain_[0][0]);

  // Each side hears four lines, half of each; no two sides the same four.
  for (int s = 0; s < kSides; ++s) {
    const float g0 = std::sqrt(side_[static_cast<std::size_t>(s)]) * .5f, g1 = std::sqrt(side_to_[static_cast<std::size_t>(s)]) * .5f;
    if (g0 < 1e-5f && g1 < 1e-5f) continue;
    const int a = s % 16, b = (s * 3 + 5) % 16, c = (s * 5 + 10) % 16, d = (s * 7 + 15) % 16;
    const float signs[4] = {1, s & 1 ? -1.0f : 1.0f, s & 2 ? -1.0f : 1.0f, s & 4 ? -1.0f : 1.0f};
    float* const to = sides[s];
    for (int i = 0; i < n; ++i) {
      const float g = g0 + (g1 - g0) * static_cast<float>(i + 1) * step;
      to[i] += g * (out[i][a] + out[i][b] * signs[1] + out[i][c] * signs[2] + out[i][d] * signs[3]);
    }
  }
  side_ = side_to_;
}

}  // namespace nl::audio
