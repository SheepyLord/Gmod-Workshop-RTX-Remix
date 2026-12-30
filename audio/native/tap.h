#pragma once
// Between the game's mixer and ours. Every sound the game mixes comes by here with its samples and its record; one with a place in the world is taken and
// played by the renderer, everything else goes on to the game's own function as if nobody had looked. All of it runs on the game's thread, inside its
// call for the next stretch of sound; the rays have a thread of their own.
#include "acoustics.h"
#include "device.h"
#include "render.h"

#include <array>
#include <atomic>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace nl::audio {

enum Kind : unsigned { kWeapons = 1, kVoicesKind = 2, kSteps = 4, kObjects = 8, kAmbience = 16, kAllKinds = 31 };
Kind kind_of(std::string_view name, int entity_channel);

struct Options {
  bool on = false;
  int output = 0;             // 0 by what Windows plays on, 1 headphones, 2 loudspeakers
  int head = 0;
  float size = 1, room = 1, walls = 1;
  int quality = 1;
  unsigned kinds = kAllKinds;
};
// What the add-on knows better than the game: a voice comes from a mouth, not from between the feet.
struct Place {
  int entity = 0, entity_channel = -1;  // -1: any
  V3 offset;
};
struct Counts {
  std::uint64_t sounds = 0, taken = 0, own = 0, everywhere = 0, music = 0, chat = 0, effect = 0, kept = 0, odd = 0, full = 0, blocks = 0;
  std::uint64_t cleared = 0;  // times the renderer began anew because its output was no number
};
struct Playing {
  std::string name;
  int entity = 0, entity_channel = 0;
  V3 position;
  float gain = 0, seen = 1;
  bool own = false;
};

class Tap {
 public:
  explicit Tap(bool with_thread = true);
  ~Tap();
  Tap(const Tap&) = delete;
  Tap& operator=(const Tap&) = delete;

  // Puts the module's functions into the device's table; false and the reason when the game's engine is not the one we know.
  bool install(const device::Device& device, std::string& reason);
  void remove();
  bool installed() const { return installed_; }
  bool broken() const { return broken_; }   // a fault was caught: the game mixes alone again until the next map
  bool proven() const { return proof_ >= kProof; }  // the engine calls as it should; before that nothing is taken

  void options(const Options& options);
  void heads(std::shared_ptr<const Heads> heads) { renderer_.heads(std::move(heads)); }
  void own(std::vector<int> entities, bool first_person) { own_ = std::move(entities), first_person_ = first_person; }
  void places(std::vector<Place> places) { places_ = std::move(places); }
  void test(bool on);
  float test_angle() const { return test_.voice >= 0 ? test_.angle : -1; }

  // Keeps the next seconds of the finished mix, as the loudspeaker gets it before the volume (two channels, 16 bits), for a bug report or a test.
  void record(float seconds);
  const std::vector<std::int16_t>& recorded() const { return record_; }

  Acoustics& acoustics() { return acoustics_; }
  const Counts& counts() const { return counts_; }
  std::vector<Playing> playing() const;
  Output output() const { return renderer_.output(); }
  float milliseconds() const { return milliseconds_; }  // of the game's thread for a block, all we do there, smoothed
  float longest() { return std::exchange(longest_, 0.0f); }  // the longest block since this was asked last
  std::size_t bytes() const { return renderer_.bytes(); }
  std::shared_ptr<const Acoustics::Answers> answers() { return acoustics_.answers(); }

 private:
  static constexpr int kProof = 4;
  enum class Fate : std::uint8_t { ours, own, game };
  struct Track {
    const device::Channel* channel = nullptr;
    int id = 0, voice = -1;
    const void* sound = nullptr;
    Fate fate = Fate::game;
    unsigned serial = 0;
    std::uint64_t block = 0;
    int silent = 0;               // samples since the game last gave any
    // the last piece taken, to tell the next one from the same piece for another bus
    const void* data = nullptr;
    int offset = -1, count = 0;
    SoundState state;
    SourceQuery query;
    SoundAnswer first;
    std::string name;
    int entity = 0, entity_channel = 0;
    float seen = 1;
  };
  struct Test {
    int voice = -1;
    unsigned serial = 0, noise = 1;
    double time = 0;
    float angle = 0, low = 0;
    SourceQuery query;
    SoundAnswer first;
  };

  template <int slot>
  static void on_mix(void*, device::Channel*, const void*, int, int, int, int, int);
  static void on_begin(void*, int);
  static void on_dsp(void*, int, device::Pair*, device::Pair*, device::Pair*, int);
  static void on_transfer(void*, std::int64_t);
  static void on_listener(void*, const float*, const float*, const float*, const float*);
  static void on_clear(void*);
  static void* ours(int slot);

  void mix(int slot, void* self, device::Channel* channel, const void* data, int output_offset, int input_offset, int rate, int count, int compress);
  bool take(int slot, device::Channel& channel, const void* data, int output_offset, int input_offset, int rate, int count);  // false: the game's
  bool take_guarded(int slot, device::Channel& channel, const void* data, int output_offset, int input_offset, int rate, int count);
  bool finish_guarded(device::Pair* front, device::Pair* rear, device::Pair* centre, int samples);
  void finish(device::Pair* front, device::Pair* rear, device::Pair* centre, int samples);
  bool round_guarded(float seconds);
  void fail() { broken_ = true, wanted_ = false; }
  void forget();  // every voice is gone, so every sound begins anew
  Track& track(const device::Channel* channel);
  Fate judge(const device::Channel& channel, Track& track);
  bool is_own(int entity) const;  // the player's own sound, heard from his own eyes
  void look(const device::Channel& channel, Track& track);
  void end(Track& track);
  void sound_test(std::vector<SourceQuery>& queries);
  void choose_output(void* self);
  void work(const std::stop_token& stop);

  device::Device device_;
  bool with_thread_, installed_ = false, broken_ = false;

  Options options_;
  Renderer renderer_;
  Acoustics acoustics_;
  std::vector<int> own_;
  std::vector<Place> places_;
  bool first_person_ = true;

  std::array<Track, 256> tracks_;
  Listener listener_;
  bool open_ = false;               // inside a block
  int samples_ = 0;
  float looked_ = 0;                // milliseconds of this block that went into the first looks at new sounds
  // The engine is known by its table and its records. Whether it also calls as we think shows only when it does: the blocks in a row that did.
  int proof_ = 0, fits_ = 0;        // fits_: of this block, 1 so far, -1 no
  std::int64_t painted_ = -1;
  std::uint64_t block_ = 1;
  unsigned serial_ = 0;
  device::Pair *paint_ = nullptr, *paint_rear_ = nullptr, *paint_centre_ = nullptr, *last_front_ = nullptr, *last_rear_ = nullptr, *last_centre_ = nullptr;
  device::Pair *other_ = nullptr, *room_ = nullptr;
  int room_sure_ = 0;
  bool room_known_ = false;         // ours, from the rays
  float limit_ = 1, milliseconds_ = 0, spent_ = 0, longest_ = 0;
  std::vector<std::int16_t> record_;
  std::size_t record_left_ = 0;
  Test test_;
  Counts counts_;
  std::vector<SourceQuery> queries_;
  alignas(32) float work_[4 * kMaxBlock + 64]{};
  alignas(32) float out_[5][kMaxBlock + 4]{};

  std::atomic<int> endpoint_{0};    // 0 unknown, 1 loudspeakers, 2 on the head
  std::atomic<int> quality_{1};
  std::atomic<bool> wanted_{false}, rays_failed_{false};
  std::mutex sleep_;
  std::condition_variable_any wake_;
  std::jthread thread_;
};

}  // namespace nl::audio
