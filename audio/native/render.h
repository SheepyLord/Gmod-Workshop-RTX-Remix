#pragma once
// Sounds with a place, made into what two ears hear (or two to five loudspeakers). Block by block, as the game asks; nothing is late but the half
// millisecond of the filters. Knows no game and no rays: a sound's samples, where it is, and the answers go in.
#include "answers.h"
#include "heads.h"
#include "kernels.h"
#include "resampler.h"
#include "tail.h"

#include <memory>
#include <vector>

namespace nl::audio {

constexpr int kMaxBlock = 1020;  // the game's own
constexpr int kVoices = 128;     // as many as it has channels

enum class Output : std::uint8_t { headphones, stereo, quad, five };  // five: with a middle one in front

struct Listener {
  V3 position;
  V3 ahead{1, 0, 0}, left{0, 1, 0}, up{0, 0, 1};
  bool operator==(const Listener& o) const {
    const auto same = [](V3 a, V3 b) { return a.x == b.x && a.y == b.y && a.z == b.z; };
    return same(position, o.position) && same(ahead, o.ahead) && same(left, o.left) && same(up, o.up);
  }
};

struct SoundState {
  V3 position;
  float gain = 0;    // as loud as the game wants it here, walls not counted
  float spread = 0;  // 0 a point, 1 all around the listener
  bool own = false;  // the game plays the sound itself (what the player holds and does): only the room's answer is made here
};

class Renderer {
 public:
  Renderer();
  void heads(std::shared_ptr<const Heads> heads);
  void setup(Output output, int head, float size);
  Output output() const { return output_; }

  // A free voice, or -1. It is the caller's until it is closed; a closed one sounds out by itself.
  int open();
  void close(int voice);
  void clear();  // everything silent at once (the game emptied its buffer)
  bool busy(int voice) const { return voices_[static_cast<std::size_t>(voice)].state != State::free; }
  int active() const;

  void begin(int samples);              // the next block
  float* input(int voice);              // its samples at 44.1 kHz: zero until written
  Resampler& resampler(int voice) { return voices_[static_cast<std::size_t>(voice)].resampler; }
  void sound(int voice, const SoundState& state, const SoundAnswer& answer);
  void room(const RoomAnswer& answer) { room_ = answer; }
  // Adds the block: left and right, then rear left and right, then the middle, as many as the output has (others may be null).
  void render(const Listener& listener, float* const out[5]);

  std::size_t bytes() const;

 private:
  static constexpr int kStep = 256;           // the head filters follow a movement in steps of 5.8 ms
  static constexpr int kRing = 8192;          // of a voice: its reflections come from 0.18 s back at most
  static constexpr int kEchoRing = 65536;
  static constexpr int kBase = 24;            // samples; the nearer ear is earlier than the middle of the head
  static constexpr int kGlide = 16;           // taps of the fractional delay
  static constexpr int kPast = 80;            // of a voice's own signal
  static constexpr int kSideTaps = 144;       // a side's filter has its delay in it
  enum class State : std::uint8_t { free, open, closing };

  struct Ear {
    EarFilter filter;
    V3 direction;                 // the filter is for this one,
    float near = 0, spread = -1;  // and for this nearness
    bool behind = false;          // its delay is still on the way there: it goes by steps
    alignas(32) float past[kTaps + kStep]{};
  };
  // One way a sound comes in by: straight, or round an edge.
  struct Way {
    bool on = false;
    Bands gain;
    V3 direction;                 // the bent one's, in the map; it glides
    int delay = 0;
    float speaker[5]{};
    Ear ear[2];
    alignas(32) float mono[kPast + kStep]{};
  };
  struct Bounce {
    unsigned id = 0;
    int delay = 0;
    Bands gain;
    std::array<float, kSides> side{};
  };
  struct Voice {
    State state = State::free;
    bool fresh = true, given = false;
    int idle = 0;
    Resampler resampler;
    SoundState now, next;
    SoundAnswer had, answer;      // at the end of the last block, and of this one
    float low_state[2]{}, high_state[2]{};
    std::vector<float> ring;      // three bands, each written twice so that any stretch is in one piece
    alignas(32) float in[kMaxBlock + 4]{};
    Way straight, bent;
    std::array<Bounce, kEarly + 4> bounce{};
    Bands late;
    float echo = 0;
  };
  // Where a sound is for the two ears at one moment.
  struct Aim {
    V3 direction[2];
    float near[2] = {1, 1};
    float spread = 0, distance = 0;
  };
  const float* past(const Voice& v, int band, int delay) const;
  void split(Voice& v);
  void voice(Voice& v, const Listener& from, const Listener& to, float* const out[5]);
  void way(Voice& v, Way& w, const Bands& gain, const Aim& aim, int delay, int at, int n, float* const out[5]);
  Aim aim(const Listener& l, V3 source, float spread) const;
  void bounce(Voice& v, const Listener& to);
  void echoes(const Listener& to);
  void sides(float* const out[5]);
  void speakers(V3 direction, float spread, float gain[5]) const;
  void aim_sides();
  static V3 local(const Listener& l, V3 v) { return {v.dot(l.ahead), v.dot(l.left), v.dot(l.up)}; }

  const Kernels& k_;
  std::shared_ptr<const Heads> heads_;
  Output output_ = Output::headphones;
  int head_ = 0, n_ = 0;
  float size_ = 1;
  std::vector<Voice> voices_;
  RoomAnswer room_;
  Tail tail_;
  Listener last_;
  bool heard_ = false;
  std::uint32_t clock_ = 0;  // samples since the beginning, for the rings
  // sums of the block
  std::vector<float> side_;     // kSides signals with their past in front
  std::vector<float> room_in_, echo_in_[kBands], echo_ring_;
  std::array<Bounce, kEchoes + 4> echo_{};
  int echo_idle_ = 1 << 24;
  alignas(32) float side_filter_[kSides][2][kSideTaps]{};
  float side_speaker_[kSides][5]{};
  bool filters_ = false;
  int side_idle_ = 1 << 24;
  alignas(32) float scratch_[kMaxBlock + 4]{};
};

}  // namespace nl::audio
