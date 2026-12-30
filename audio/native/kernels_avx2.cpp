// Compiled with /arch:AVX2. Nothing but intrinsics and functions of this file in here: an inline function of a shared header would be built with AVX2
// too, and the linker may give that copy to the whole module.
#include "kernels.h"

#include <immintrin.h>

namespace nl::audio {
namespace {

inline float sum(__m256 v) {
  const __m128 half = _mm_add_ps(_mm256_castps256_ps128(v), _mm256_extractf128_ps(v, 1));
  const __m128 pair = _mm_add_ps(half, _mm_movehl_ps(half, half));
  return _mm_cvtss_f32(_mm_add_ss(pair, _mm_shuffle_ps(pair, pair, 1)));
}
inline __m256 count_up() { return _mm256_setr_ps(1, 2, 3, 4, 5, 6, 7, 8); }

void fir(const float* in, const float* a, const float* b, int count, float* out, int n) {
  int i = 0;
  if (a == b) {
    for (; i + 32 <= n; i += 32) {
      __m256 s0 = _mm256_setzero_ps(), s1 = s0, s2 = s0, s3 = s0;
      const float* x = in + i;
      for (int k = 0; k < count; ++k, --x) {
        const __m256 tap = _mm256_broadcast_ss(a + k);
        s0 = _mm256_fmadd_ps(tap, _mm256_loadu_ps(x), s0);
        s1 = _mm256_fmadd_ps(tap, _mm256_loadu_ps(x + 8), s1);
        s2 = _mm256_fmadd_ps(tap, _mm256_loadu_ps(x + 16), s2);
        s3 = _mm256_fmadd_ps(tap, _mm256_loadu_ps(x + 24), s3);
      }
      _mm256_storeu_ps(out + i, _mm256_add_ps(_mm256_loadu_ps(out + i), s0));
      _mm256_storeu_ps(out + i + 8, _mm256_add_ps(_mm256_loadu_ps(out + i + 8), s1));
      _mm256_storeu_ps(out + i + 16, _mm256_add_ps(_mm256_loadu_ps(out + i + 16), s2));
      _mm256_storeu_ps(out + i + 24, _mm256_add_ps(_mm256_loadu_ps(out + i + 24), s3));
    }
    for (; i < n; ++i) {
      float s = 0;
      for (int k = 0; k < count; ++k) s += a[k] * in[i - k];
      out[i] += s;
    }
    return;
  }
  const float step = 1.0f / static_cast<float>(n);
  const __m256 steps = _mm256_set1_ps(step);
  for (; i + 16 <= n; i += 16) {
    __m256 a0 = _mm256_setzero_ps(), a1 = a0, b0 = a0, b1 = a0;
    const float* x = in + i;
    for (int k = 0; k < count; ++k, --x) {
      const __m256 x0 = _mm256_loadu_ps(x), x1 = _mm256_loadu_ps(x + 8);
      const __m256 ta = _mm256_broadcast_ss(a + k), tb = _mm256_broadcast_ss(b + k);
      a0 = _mm256_fmadd_ps(ta, x0, a0);
      a1 = _mm256_fmadd_ps(ta, x1, a1);
      b0 = _mm256_fmadd_ps(tb, x0, b0);
      b1 = _mm256_fmadd_ps(tb, x1, b1);
    }
    const __m256 at = _mm256_set1_ps(static_cast<float>(i));
    const __m256 w0 = _mm256_mul_ps(_mm256_add_ps(at, count_up()), steps);
    const __m256 w1 = _mm256_fmadd_ps(_mm256_set1_ps(8), steps, w0);
    const __m256 y0 = _mm256_fmadd_ps(w0, _mm256_sub_ps(b0, a0), a0), y1 = _mm256_fmadd_ps(w1, _mm256_sub_ps(b1, a1), a1);
    _mm256_storeu_ps(out + i, _mm256_add_ps(_mm256_loadu_ps(out + i), y0));
    _mm256_storeu_ps(out + i + 8, _mm256_add_ps(_mm256_loadu_ps(out + i + 8), y1));
  }
  for (; i < n; ++i) {
    float p = 0, q = 0;
    for (int k = 0; k < count; ++k) p += a[k] * in[i - k], q += b[k] * in[i - k];
    out[i] += p + (q - p) * step * static_cast<float>(i + 1);
  }
}

void add(const float* in, float g0, float g1, float* out, int n) {
  if (g0 == 0 && g1 == 0) return;
  const float step = (g1 - g0) / static_cast<float>(n);
  int i = 0;
  __m256 g = _mm256_fmadd_ps(_mm256_set1_ps(step), count_up(), _mm256_set1_ps(g0));
  const __m256 on = _mm256_set1_ps(step * 8);
  for (; i + 8 <= n; i += 8) {
    _mm256_storeu_ps(out + i, _mm256_fmadd_ps(_mm256_loadu_ps(in + i), g, _mm256_loadu_ps(out + i)));
    g = _mm256_add_ps(g, on);
  }
  for (; i < n; ++i) out[i] += in[i] * (g0 + step * static_cast<float>(i + 1));
}

void bands(const float* low, const float* middle, const float* high, const float* g0, const float* g1, float* out, int n) {
  const float s = 1.0f / static_cast<float>(n);
  const float a = (g1[0] - g0[0]) * s, b = (g1[1] - g0[1]) * s, c = (g1[2] - g0[2]) * s;
  __m256 ga = _mm256_fmadd_ps(_mm256_set1_ps(a), count_up(), _mm256_set1_ps(g0[0]));
  __m256 gb = _mm256_fmadd_ps(_mm256_set1_ps(b), count_up(), _mm256_set1_ps(g0[1]));
  __m256 gc = _mm256_fmadd_ps(_mm256_set1_ps(c), count_up(), _mm256_set1_ps(g0[2]));
  const __m256 da = _mm256_set1_ps(a * 8), db = _mm256_set1_ps(b * 8), dc = _mm256_set1_ps(c * 8);
  int i = 0;
  for (; i + 8 <= n; i += 8) {
    __m256 y = _mm256_fmadd_ps(_mm256_loadu_ps(low + i), ga, _mm256_loadu_ps(out + i));
    y = _mm256_fmadd_ps(_mm256_loadu_ps(middle + i), gb, y);
    y = _mm256_fmadd_ps(_mm256_loadu_ps(high + i), gc, y);
    _mm256_storeu_ps(out + i, y);
    ga = _mm256_add_ps(ga, da);
    gb = _mm256_add_ps(gb, db);
    gc = _mm256_add_ps(gc, dc);
  }
  for (; i < n; ++i) {
    const float t = static_cast<float>(i + 1);
    out[i] += low[i] * (g0[0] + a * t) + middle[i] * (g0[1] + b * t) + high[i] * (g0[2] + c * t);
  }
}

float dot(const float* a, const float* b, int count) {
  __m256 s = _mm256_setzero_ps();
  int i = 0;
  for (; i + 8 <= count; i += 8) s = _mm256_fmadd_ps(_mm256_loadu_ps(a + i), _mm256_loadu_ps(b + i), s);
  float total = sum(s);
  for (; i < count; ++i) total += a[i] * b[i];
  return total;
}

}  // namespace

extern const Kernels kAvx2Kernels{"AVX2", fir, add, bands, dot};

}  // namespace nl::audio
