#pragma once
// What the rays find out about each sound and about the place the listener is in. Round by round, some twenty times a second, on one thread of its own;
// a sound that has just begun gets its first answer at once, from the last round's knowledge of the place.
//
//  - in sight or not: rays to a small ball around the source, so that a corner covers it bit by bit;
//  - through the walls: the straight line, what is in its way and how deep;
//  - round the edges: the shortest way through the open that chance finds, pulled tight and kept from round to round; Maekawa's screen gives its loss;
//  - reflections: the source mirrored on the surfaces around, each checked by rays, twice for the strongest;
//  - the tail: paths from the listener that lose what each surface swallows. How fast they lose it is the decay, whence they return is its side, and the
//    source's light on where they were is its strength.
#include "answers.h"
#include "render.h"
#include "scene.h"

#include <cstdint>
#include <memory>
#include <mutex>
#include <vector>

namespace nl::audio {

struct SourceQuery {
  unsigned serial = 0;
  V3 position;
  float radius = 10;       // units
  float multiplier = 0;    // the game's, of distance
  unsigned thing = 0;      // the moving thing it belongs to: it does not hide itself
  bool own = false;        // at the listener's own hands
};
struct AcousticSettings {
  int quality = 1;         // 0 to 2
  float walls = 1;         // 1: as designed
  float room = 1;
};

class Acoustics {
 public:
  Acoustics();

  // The game's thread. None of these waits for the other thread: what cannot be had this time is had next time.
  void world(std::shared_ptr<const Scene> scene);   // null: nowhere; every sound then is in the open
  void things(std::shared_ptr<const Things> things);
  void settings(const AcousticSettings& settings);
  void ask(V3 listener, const std::vector<SourceQuery>& sources);
  SoundAnswer begin(V3 listener, const SourceQuery& source);  // for a sound that was not there before
  struct Answers {
    std::vector<std::pair<unsigned, SoundAnswer>> sounds;  // by serial, rising
    RoomAnswer room;
    unsigned rounds = 0, rays = 0;
    float milliseconds = 0;
  };
  std::shared_ptr<const Answers> answers();

  // The other thread: one round, `seconds` after the last one. False when there is nothing to do.
  bool round(float seconds);

 private:
  struct Random {
    std::uint64_t state = 0x853c49e6748fea9bull;
    std::uint32_t next();
    float real() { return static_cast<float>(next() >> 8) * (1.0f / 16777216.0f); }
    int below(int n) { return static_cast<int>((static_cast<std::uint64_t>(next()) * static_cast<std::uint32_t>(n)) >> 32); }
    V3 direction();
  };
  // A surface that may mirror a sound: a plane, whichever brushes show it.
  struct Mirror {
    V3 n;
    float d = 0;
    Matter matter = Matter::generic;
    unsigned id = 0;
    float weight = 0;
  };
  struct Vertex {
    V3 point, normal;
    Bands power;
    float way = 0;
  };
  // What a round knows about the place. Never changed once it is handed out.
  struct Field {
    V3 listener;
    std::vector<Vertex> vertices;
    int paths = 1;
    std::vector<V3> open;        // points the listener sees
    std::vector<V3> doors;       // corners some sound goes round already: the next one is likely to take the same way
    std::vector<Mirror> mirrors;
    Bands onward;                // share of the power a further reflection keeps, for what comes after the last vertex
    float echo_way = 40;         // metres, the mean of the echoes'
  };
  struct Bend {
    int count = 0;               // 0: no way known
    V3 at[2];
    float length = 0;
  };
  struct Found {
    Reflection reflection;
    int missed = 0;
  };
  struct Source {
    SourceQuery query;
    Random random;
    V3 place;                    // out of the wall it may sit in
    V3 ball[16];
    bool settled = false, inside = false;  // inside: it sits in a wall, and the place is the side towards the listener
    V3 settled_at, settled_for;
    Bend bend;
    std::vector<V3> open;        // points it sees
    std::vector<Mirror> mirrors; // surfaces around it
    std::vector<Found> found;
    Bands wall = Bands::all(1);
    float seen = 1;
    Bands late, whole;           // the source's light on the walls the paths met, and what it would be if nothing stood between
    SoundAnswer answer;
    bool fresh = true;
  };
  struct Effort {
    int paths, seen, search, better, mirrors, twice, tail;  // search: tries while no way round is known; better: once one is
  };
  static Effort effort(int quality, bool first);

  static void solve(Source& s, const World& world, V3 listener, const Field& field, const AcousticSettings& settings, const Effort& effort, float seconds,
                    unsigned& rays);
  static void settle(Source& s, const World& world, V3 listener, unsigned& rays);
  static void bend(Source& s, const World& world, V3 listener, const Field& field, int search, unsigned& rays);
  static void mirrors(Source& s, const World& world, V3 listener, const Field& field, const Effort& effort, float room, float seconds, unsigned& rays);
  std::shared_ptr<const Field> walk(const World& world, V3 listener, int paths, float seconds, unsigned& rays);
  void echoes(const World& world, V3 listener, Field& field, float seconds, unsigned& rays);
  static void note(std::vector<Mirror>& mirrors, V3 n, float d, Matter matter, float weight, std::size_t most);

  void start_over();             // the other thread: what the rounds carry on is forgotten
  void hand_over();              // with the lock held
  void try_hand_over();
  // What the game's thread has for the other one, until the lock is free.
  std::shared_ptr<const Scene> next_scene_;
  std::shared_ptr<const Things> next_things_;
  AcousticSettings next_settings_;
  bool new_scene_ = false, new_things_ = false, new_settings_ = false;

  // between the threads
  mutable std::mutex mutex_;
  std::shared_ptr<const Scene> scene_;
  std::shared_ptr<const Things> things_;
  AcousticSettings settings_;
  V3 listener_;
  std::vector<SourceQuery> asked_;
  std::vector<Source> arrived_;
  std::shared_ptr<const Field> field_;
  std::shared_ptr<const Answers> answers_;

  // the game's thread: its own hold on what the other one handed out, renewed whenever the lock is free
  struct Known {
    std::shared_ptr<const Scene> scene;
    std::shared_ptr<const Things> things;
    std::shared_ptr<const Field> field;
    std::shared_ptr<const Answers> answers;
    AcousticSettings settings;
  } known_;
  std::vector<Source> waiting_;

  // the other thread
  std::vector<Source> sources_;
  Random walker_;
  static constexpr int kBins = 96;           // of 25 ms
  std::vector<float> decay_;                 // kBands * kBins, smoothed
  std::array<float, kSides> side_{};
  std::vector<Mirror> mirrors_;
  RoomAnswer room_;
  std::vector<Found> echoes_;
  bool walked_ = false, nowhere_ = false;
  V3 walked_from_;
  float since_walk_ = 1e9f;
  unsigned rounds_ = 0;
};

}  // namespace nl::audio
