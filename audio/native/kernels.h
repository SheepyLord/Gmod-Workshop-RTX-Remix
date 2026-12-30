#pragma once
// The inner loops of the sound, built twice: for any 64-bit processor, and for those with AVX2 and FMA. One table of functions, chosen once.

namespace nl::audio {

struct Kernels {
  const char* name;
  // out[i] += the sum over k of taps[k] * in[i - k], going from the filter `a` to the filter `b` over the n samples (one of them when they are the
  // same pointer). `in` has at least taps - 1 samples before it. `count` is a multiple of 8.
  void (*fir)(const float* in, const float* a, const float* b, int count, float* out, int n);
  // out[i] += in[i] * g, g going from g0 to g1.
  void (*add)(const float* in, float g0, float g1, float* out, int n);
  // out[i] += the sum over the three bands of in[band][i] * g[band], each going from g0 to g1.
  void (*bands)(const float* low, const float* middle, const float* high, const float* g0, const float* g1, float* out, int n);
  // The sum of a[k] * b[k].
  float (*dot)(const float* a, const float* b, int count);
};

const Kernels& kernels();         // the best this processor runs
const Kernels& plain_kernels();
const Kernels* avx2_kernels();    // null when this processor has none

}  // namespace nl::audio
