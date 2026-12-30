#include "resampler.h"

#include "kernels.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace nl::audio {
namespace {

constexpr int kWidth = 16, kPhases = 128, kCuts = 6;
constexpr double kPi = 3.14159265358979323846;

// Kaiser's window on the ideal low-pass, at six cut-offs for sounds that play faster than they were recorded.
struct Table {
  alignas(32) float row[kCuts][kPhases + 1][kWidth];
  static double cut(int i) {
    constexpr double cuts[kCuts] = {1, .84, .7, .58, .48, .38};
    return cuts[i];
  }
  static double bessel(double x) {
    double sum = 1, term = 1;
    for (int k = 1; k < 30; ++k) term *= (x / 2 / k) * (x / 2 / k), sum += term;
    return sum;
  }
  Table() {
    for (int c = 0; c < kCuts; ++c)
      for (int p = 0; p <= kPhases; ++p) {
        double sum = 0, value[kWidth];
        for (int k = 0; k < kWidth; ++k) {
          const double x = k - 7 - static_cast<double>(p) / kPhases;  // the sample's place seen from the output
          const double w = std::max(1 - (x / 8) * (x / 8), 0.0), y = x * cut(c) * kPi;
          value[k] = (std::abs(y) < 1e-9 ? 1 : std::sin(y) / y) * bessel(7.5 * std::sqrt(w)) / bessel(7.5);
          sum += value[k];
        }
        for (int k = 0; k < kWidth; ++k) row[c][p][k] = static_cast<float>(value[k] / sum);
      }
  }
};
const Table& table() {
  static const Table it;
  return it;
}

}  // namespace

void Resampler::reset() { std::memset(past_, 0, sizeof(past_)); }

void Resampler::run(const float* fresh, int amount, double from, double step, float* out, int count) {
  alignas(32) float work[kPast + kMost + kWidth];
  amount = std::clamp(amount, 0, kMost);
  std::memcpy(work, past_, sizeof(past_));
  if (amount) std::memcpy(work + kPast, fresh, static_cast<std::size_t>(amount) * sizeof(float));
  const int end = kPast + amount;
  double at = kPast + from - kLate;
  if (step == 1 && from == 0) {
    // At the recording's own rate and pitch the sound goes through as it is.
    const int first = kPast - kLate;
    for (int i = 0; i < count; ++i) out[i] = first + i < end ? work[first + i] : 0;
  } else {
    int c = 0;
    while (c + 1 < kCuts && Table::cut(c) * step > 1.02) ++c;
    const auto* const rows = table().row[c];
    const Kernels& k = kernels();
    for (int i = 0; i < count; ++i, at += step) {
      const int whole = static_cast<int>(at);
      if (whole + 8 >= end) {
        out[i] = 0;
        continue;
      }
      const double fine = (at - whole) * kPhases;
      const int phase = static_cast<int>(fine);
      const float part = static_cast<float>(fine - phase);
      const float* const x = work + whole - 7;
      const float a = k.dot(x, rows[phase], kWidth), b = k.dot(x, rows[phase + 1], kWidth);
      out[i] = a + (b - a) * part;
    }
  }
  std::memcpy(past_, work + end - kPast, sizeof(past_));
}

}  // namespace nl::audio
