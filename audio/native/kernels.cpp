#include "kernels.h"

#include <intrin.h>

namespace nl::audio {
extern const Kernels kAvx2Kernels;  // kernels_avx2.cpp

namespace {

void fir(const float* in, const float* a, const float* b, int count, float* out, int n) {
  if (a == b) {
    for (int k = 0; k < count; ++k) {
      const float tap = a[k];
      const float* const x = in - k;
      for (int i = 0; i < n; ++i) out[i] += tap * x[i];
    }
    return;
  }
  const float step = 1.0f / static_cast<float>(n);
  for (int k = 0; k < count; ++k) {
    const float tap = a[k], change = (b[k] - a[k]) * step;
    const float* const x = in - k;
    for (int i = 0; i < n; ++i) out[i] += (tap + change * static_cast<float>(i + 1)) * x[i];
  }
}

void add(const float* in, float g0, float g1, float* out, int n) {
  if (g0 == 0 && g1 == 0) return;
  const float step = (g1 - g0) / static_cast<float>(n);
  for (int i = 0; i < n; ++i) out[i] += in[i] * (g0 + step * static_cast<float>(i + 1));
}

void bands(const float* low, const float* middle, const float* high, const float* g0, const float* g1, float* out, int n) {
  const float s = 1.0f / static_cast<float>(n);
  const float a = (g1[0] - g0[0]) * s, b = (g1[1] - g0[1]) * s, c = (g1[2] - g0[2]) * s;
  for (int i = 0; i < n; ++i) {
    const float t = static_cast<float>(i + 1);
    out[i] += low[i] * (g0[0] + a * t) + middle[i] * (g0[1] + b * t) + high[i] * (g0[2] + c * t);
  }
}

float dot(const float* a, const float* b, int count) {
  float sum = 0;
  for (int i = 0; i < count; ++i) sum += a[i] * b[i];
  return sum;
}

const Kernels kPlain{"SSE2", fir, add, bands, dot};

// AVX2 and FMA in the processor, and the system saves the wide registers.
bool avx2() {
  int r[4]{};
  __cpuid(r, 0);
  if (r[0] < 7) return false;
  __cpuid(r, 1);
  constexpr int fma = 1 << 12, osxsave = 1 << 27, avx = 1 << 28;
  if ((r[2] & (fma | osxsave | avx)) != (fma | osxsave | avx)) return false;
  if ((_xgetbv(0) & 6) != 6) return false;
  __cpuidex(r, 7, 0);
  return (r[1] & (1 << 5)) != 0;
}

}  // namespace

const Kernels& plain_kernels() { return kPlain; }
const Kernels* avx2_kernels() {
  static const bool has = avx2();
  return has ? &kAvx2Kernels : nullptr;
}
const Kernels& kernels() {
  static const Kernels& best = avx2_kernels() ? *avx2_kernels() : kPlain;
  return best;
}

}  // namespace nl::audio
