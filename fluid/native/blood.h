#pragma once
// Blood as a liquid: threads that fly, stretch, thin out and part into drops, drops that pull themselves round, splash, gather on a wall and run down it, and drip.
// Plain C++20 without engine, Lua or renderer. One thread at a time. Lengths are the game's units (an inch), times seconds.
//
// The map is not known here. For each path the simulation asks for the way ahead as straight pieces (plan, ask, answer), and it says where drops come down
// (landing, landed, missed); whoever knows the map answers. blood_mesh.h makes the surface, blood_view.h hands it to the renderer.
#include <array>
#include <cmath>
#include <cstdint>
#include <memory>
#include <vector>

namespace nl::fluid::blood {

constexpr float kPi = 3.14159265f;
constexpr float kStep = 1.0f / 120;      // seconds of a step
constexpr unsigned kMostDrops = 1500;    // in the air; the knots of a thread are drops to be and count
constexpr unsigned kMostThreads = 48;    // of one hit
constexpr unsigned kMostWays = 384;      // paths that are asked for
constexpr unsigned kMostPools = 160;     // beads, runs and wet spots on surfaces
constexpr unsigned kMostTrail = 24;      // places of a run that its film remembers
constexpr unsigned kMostStreams = 8;
constexpr unsigned kMostColours = 32;
constexpr std::uint32_t colour_bit(unsigned colour) {
  static_assert(kMostColours == 32);
  return std::uint32_t{1} << (colour & (kMostColours - 1));
}
constexpr unsigned kMostLandings = 16;   // told at a time; the others wait a picture
constexpr float kDrying = 2.6f;          // seconds in which what has lain long enough sinks into its stain
constexpr float kMostCoordinate = 131072;

struct Vec {
  float x = 0, y = 0, z = 0;
  Vec operator+(Vec b) const { return {x + b.x, y + b.y, z + b.z}; }
  Vec operator-(Vec b) const { return {x - b.x, y - b.y, z - b.z}; }
  Vec operator*(float s) const { return {x * s, y * s, z * s}; }
  Vec operator-() const { return {-x, -y, -z}; }
  Vec& operator+=(Vec b) { return *this = *this + b; }
  float dot(Vec b) const { return x * b.x + y * b.y + z * b.z; }
  Vec cross(Vec b) const { return {y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x}; }
  float length() const { return std::sqrt(dot(*this)); }
  Vec unit(Vec otherwise = {0, 0, 1}) const {
    const float l = length();
    return l > 1e-6f ? *this * (1 / l) : otherwise;
  }
  bool valid(float bound = kMostCoordinate) const {
    return std::isfinite(x) && std::isfinite(y) && std::isfinite(z) && std::abs(x) <= bound && std::abs(y) <= bound && std::abs(z) <= bound;
  }
};
// Any two directions across a third.
inline void across(Vec n, Vec& a, Vec& b) {
  a = (std::abs(n.z) < .8f ? Vec{0, 0, 1} : Vec{1, 0, 0}).cross(n).unit({1, 0, 0});
  b = n.cross(a);
}

// The same numbers from the same seed on every computer.
struct Dice {
  std::uint32_t seed = 0x9e3779b9;
  Dice() : Dice(0) {}
  explicit Dice(std::uint32_t s) {
    seed = (s ^ 0x9e3779b9u) * 2654435761u;
    if (seed == 0) seed = 1;
    roll();
    roll();
  }
  float roll() {  // 0 to 1
    seed ^= seed << 13;
    seed ^= seed >> 17;
    seed ^= seed << 5;
    return static_cast<float>(seed >> 8) * (1.0f / 16777216);
  }
  float between(float a, float b) { return a + (b - a) * roll(); }
  float bell() { return (roll() + roll() + roll()) * (2.0f / 3) - 1; }  // -1 to 1, mostly near 0
  std::uint32_t whole() {
    roll();
    return seed;
  }
};

// Something was hit.
struct Hit {
  Vec at;
  Vec way{0, 0, 1};       // of the bullet, unit
  float gain = 1;         // how hard, 0.4 to 2.8 (blood_impacts.lua, ImpactPlan)
  unsigned drops = 147;   // how many it may become
  std::uint8_t colour = 0;
  std::uint32_t seed = 1;
};
// A hit that goes on: an artery, a thing that bleeds for a while. Told again under its id it goes on from its new place.
struct Stream {
  Vec at;
  Vec way{0, 0, 1};
  float strength = 1;     // 1: an artery; less is slower and thinner
  float seconds = 1;      // it fades over this long
  float beat = 1.6f;      // how often it surges a second; 0: evenly
  std::uint8_t colour = 0;
  std::uint32_t seed = 1;
};

enum class About : std::uint8_t {
  Flight,  // the way of something that flies
  Along,   // a run's way ahead, just above its surface
  Into,    // from there into the surface: whether it goes on
  Beyond   // what stands ahead of a flat splash
};
struct Ask {
  Vec from, to;
  About about = About::Flight;
  std::uint16_t who = 0;
};
// Something came down that may leave a mark. Runs tell of the marks they leave, one for each piece of their way.
struct Landing {
  enum Kind : std::uint8_t { Drop = 1, Run = 2 };
  Kind kind = Drop;
  std::uint8_t colour = 0;
  Vec at, normal, velocity;  // of a run: its lower end, its surface, and from its upper end to the lower one
  float radius = 0;          // of the drop as a ball; of a run: half its width
  float since = 0;           // of a drop: so many seconds before it was in the air for sure, on a straight line
  std::uint32_t thing = 0;
};

// A curve from the middle of a drop to the neck of the thread to its neighbour, or to its own tip.
struct Half {
  Vec end, leave, arrive;  // where it ends; its direction there and at the middle, times its length
  float neck = 0;          // radius at its end
  float point = 0;         // 1: runs out as a thread does where it tears; 0: round
  float reach = 1;         // the drop takes this share of it, the rest is an even thread
};
// How far along its half of a thread a drop reaches: all of it in a fresh one; the more it necks the more gathers round the middle, and a filament is left.
inline float gathers(float pinch, float half, float radius) {
  const float t = pinch < .7f ? pinch * (1 / .7f) : 1, b = t * t * (3 - 2 * t), near_ = 1.5f * radius;
  return near_ < half ? half + (near_ - half) * b : half;
}
struct Shape {
  Vec at;
  float radius = 0;        // at the middle
  std::array<Half, 2> half;  // towards the one before it in the thread, and the next
};

// On a surface: a bead that lies, runs or hangs, with the film that it left.
struct Pool {
  enum State : std::uint8_t { Gone, Spreads, Lies, Runs, Hangs, Dries };
  State state = Gone;
  std::uint8_t colour = 0;
  std::uint8_t ahead = 0;     // of its way: 0 the next piece is asked for, 1 whether the surface goes on there, 2 something stands there, 3 the surface ends there
  std::uint8_t halving = 0;   // how often that piece was halved to find where it ends; of one that hangs: how often it dripped
  std::uint8_t trail = 0;     // places in `film`
  bool still = false;         // it is in the still mesh
  bool walled = false;        // of a wall or a slope, where blood runs
  Vec at, normal, down;       // down: where it would run, unit; nothing on a level floor
  Vec wall;                   // the normal of the surface under its film; that of a bead over an edge is another
  Vec along;                  // it is drawn out this way
  float longer = 1;           // so many times
  float volume = 0;
  float wide = 0, high = 0;   // half its width, and its height, as they are now
  float speed = 0, went = 0, reach = 0, turn = 0;  // how far it has gone; how far its way is known; from where on `to` and `to_normal` are its surface
  float age = 0;
  double until = 0, next = 0;  // clock times: when it dries, when it drips next
  float holds = 0;            // volume above which it runs
  float quicken = 0;          // 1 while blood still comes in
  std::uint32_t thing = 0, seed = 0;
  Vec to, to_normal;          // where its known way ends
  Vec from;                   // where it began to run
  float piece = 0;            // how long the piece is that was asked for
  std::array<Vec, kMostTrail> film;
  std::array<float, kMostTrail> film_wide;
  // As it was drawn last.
  Vec seen;
  float seen_wide = 0, seen_high = 0;
  bool fresh = true;
};

struct Stats {
  unsigned drops = 0, threads = 0, ways = 0, pools = 0, running = 0;
  std::uint64_t hits = 0, refused = 0, tears = 0, landings = 0, splashes = 0, drips = 0, blind = 0;
  std::uint64_t lost = 0;  // drops large enough for a mark that never came down anywhere
};

class Blood {
 public:
  Blood();
  Blood(const Blood&) = delete;
  Blood& operator=(const Blood&) = delete;

  // How many drops it made; 0: there is no room.
  unsigned hit(const Hit& what);
  // How many of so many a hit would get beside so many others. No hit takes more than half of what is left: the next ones want some too.
  static unsigned room(unsigned others, unsigned wanted);
  // One drop. False: there is no room.
  bool fling(Vec at, Vec velocity, float radius, std::uint8_t colour);
  bool stream(std::uint32_t id, const Stream& says);
  void end(std::uint32_t id);
  // What lies on this thing comes off: it moved, or it is gone.
  void let_go(std::uint32_t thing, Vec velocity);
  void clear();
  // After processing the game's replies, retire selected colours before the next simulation step.
  void retire(std::uint32_t mask);

  // One picture's time. Steps are fixed; what is left over is `owed`, and everything is drawn that much ahead.
  void step(float seconds);
  float owed() const { return owed_; }
  bool flies() const { return count_ > 0 || !waiting_.empty(); }
  bool busy() const;       // something moves, or wants to be drawn anew
  float rests() const;     // else: in how many seconds something will
  std::uint32_t colours() const;  // colours still referenced, including pending contacts and wet surfaces

  // What it wants to know of the map, the most urgent first.
  unsigned plan(unsigned most);
  unsigned asks() const { return static_cast<unsigned>(asks_.size()); }
  const Ask& ask(unsigned i) const { return asks_[i]; }
  // share: how much of that way is free, 1 all of it; less than 0: it lies in something solid.
  void answer(unsigned i, float share, Vec normal);

  // What came down. Each is told once: landed (stays: on something that keeps it; else it is gone) or missed (there is nothing: it flies on).
  unsigned landings() const { return offered_; }
  const Landing& landing(unsigned i) const { return waiting_[i].landing; }
  void landed(unsigned i, Vec at, Vec normal, std::uint32_t thing, bool stays);
  void missed(unsigned i);

  Stats stats() const;
  float sum() const;       // volume of all that flies

  // For the surface (blood_mesh.cpp) and for tests.
  unsigned count() const { return count_; }
  Vec place(unsigned i) const { return {x_[i], y_[i], z_[i]}; }
  Vec moves(unsigned i) const { return {vx_[i], vy_[i], vz_[i]}; }
  float size(unsigned i) const { return r_[i]; }        // its radius as a ball
  float amount(unsigned i) const { return volume_[i]; }
  int next(unsigned i) const { return next_[i]; }
  int before(unsigned i) const { return prev_[i]; }
  float necks(unsigned i) const { return pinch_[i]; }   // the thread to the next one: 1 and it tears
  float stretch(unsigned i, unsigned side) const { return cap_[side][i]; }  // how much longer than round its end is, in its radius
  float tip(unsigned i, unsigned side) const { return point_[side][i]; }    // how pointed
  Vec lies(unsigned i) const { return {ax_[i], ay_[i], az_[i]}; }           // from its front to its back
  float fades(unsigned i) const;  // 1; less when it is about to be gone
  std::uint8_t tint(unsigned i) const { return colour_[i]; }
  Shape& seen(unsigned i) { return seen_[i]; }   // as it was drawn last; radius 0: never
  std::array<Pool, kMostPools>& pools() { return *pools_; }
  bool changed() const { return changed_; }       // what lies still is another than the still mesh shows
  void baked() { changed_ = false; baked_ = clock_; }
  bool may_bake() const { return changed_ && clock_ - baked_ >= .25; }
  double clock() const { return clock_; }

 private:
  enum Kind : std::uint8_t { Dead, Knot, Mist, Crumb };  // Crumb: of a splash; it makes no other
  struct Way {
    enum State : std::uint8_t { Free, Open, Ends };
    State state = Free;
    std::uint16_t users = 0;
    std::int16_t leader = -1;   // the drop whose path it is
    std::uint8_t solid = 0;     // how often it lay in something solid
    bool leans = false;         // of a splash that goes ahead: from here to there it is still to be asked about
    bool corner = false;        // and a wall stands there
    Vec wall;
    float wall_at = 0;
    Vec from, to, normal;
    double known = 0, asked = 0;  // clock times: until when it is known to be free, and until when that would be with the next answer
    float distance = 0;
  };
  struct Waiting {
    Landing landing;
    float volume = 0, age = 0;
    Kind kind = Knot;
  };
  struct Spring {
    Stream says;
    std::uint32_t id = 0;
    float age = 0, due = 0, wander = 0;
    std::int16_t last = -1, way = -1;
    std::uint16_t knots = 0;
    Dice dice;
    bool on = false;
  };
  struct Throw;
  template <class T>
  using Row = std::array<T, kMostDrops>;

  int add(Vec at, Vec velocity, float radius, Kind kind, std::uint8_t colour, int way);
  void sized(unsigned i, float radius);
  void link(int front, int back, float most, Dice& d);
  void unlink(unsigned i, bool torn);
  void drop(unsigned i);
  void sweep();
  void moved(unsigned from, unsigned to);
  int along(const Throw& t, Vec speed, float alike) const;
  static void arc(Throw& t, Vec from, Vec to, unsigned n, float bend, float sway);
  void strand(Throw& t, unsigned n, Vec from, float since, float most);
  void torn(Throw& t, Vec at, Vec way, unsigned drops, float speed, float wide, float thick, float curl);
  int open_way(Vec from, int leader);
  int try_way(Vec from, int leader);
  void joins(unsigned i, int way);
  void leaves(unsigned i);
  void stray(unsigned who, Vec there);
  Vec ahead(unsigned i, float seconds) const;
  void tick();
  void fly();
  void pull();
  void tear(unsigned i, float length);
  void merge(unsigned i, unsigned j);
  void wobble();
  void arrive();
  void land(unsigned i, Vec normal, float over);
  void surge(Spring& s);
  void splash(const Waiting& w, Vec at, Vec normal, float& volume);
  void gather(const Waiting& w, Vec at, Vec normal, std::uint32_t thing, float volume);
  void lives(Pool& p);
  void run(Pool& p);
  void drip(Pool& p, float volume);
  void rest(Pool& p);
  void mark(Pool& p);
  Pool* free_pool();

  // Drops, a row for each number of theirs.
  Row<float> x_, y_, z_, vx_, vy_, vz_, drag_, slow_, pull_, r_, volume_, age_, life_, pinch_, haste_, ax_, ay_, az_;
  std::array<Row<float>, 2> cap_, rate_, point_;
  Row<float> wave_[4], blunt_;  // how a drop of that size swings in one step
  Row<std::int16_t> next_, prev_, way_;
  Row<std::uint8_t> colour_, kind_;
  Row<Shape> seen_;
  unsigned count_ = 0, dead_ = 0;

  std::array<Way, kMostWays> ways_;
  std::array<Spring, kMostStreams> springs_;
  std::unique_ptr<std::array<Pool, kMostPools>> pools_;
  std::vector<Ask> asks_;
  std::vector<Waiting> waiting_;
  unsigned offered_ = 0;
  float owed_ = 0, frame_ = 1.0f / 60;
  double clock_ = 0, baked_ = -9;
  unsigned awake_ = 0;          // pools that move
  bool changed_ = false;
  Dice dice_;
  Stats stats_;
};

}  // namespace nl::fluid::blood
