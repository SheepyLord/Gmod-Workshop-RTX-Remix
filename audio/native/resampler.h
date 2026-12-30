#pragma once
// From the game's pieces of a sound (11, 22 or 44 kHz, at any pitch) to 44.1 kHz. The game draws straight lines between samples and doubles its rate by
// guessing; here every sample is weighed from sixteen neighbours, so a 22 kHz recording keeps its own highs and gets no false ones.

namespace nl::audio {

class Resampler {
 public:
  static constexpr int kLate = 9;      // input samples between a sound and its output
  static constexpr int kPast = 32;     // what is kept of the last piece
  static constexpr int kMost = 1020 * 4 + 64;  // input samples of a piece (a block of 1,020 at a pitch of 400 %)
  void reset();
  // `fresh`: the samples the game moves on by with this piece. `from`: where in the first of them the piece begins (0 to 1). `step`: input samples an
  // output sample at 44.1 kHz. Writes `count` samples.
  void run(const float* fresh, int amount, double from, double step, float* out, int count);

 private:
  float past_[kPast]{};
};

}  // namespace nl::audio
