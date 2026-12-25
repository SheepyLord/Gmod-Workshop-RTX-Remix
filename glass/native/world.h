#pragma once
#include "bsp.h"
#include "fracture.h"
#include "grain_view.h"
#include "sheet.h"
#include <memory>
#include <future>

namespace nl::glass {
struct Pose { std::uint32_t id; V3 position,angles; bool sleeping; };
constexpr unsigned kMaxSceneBodies=96,kMaxDamageEvents=64,kMaxRegions=32;
constexpr unsigned kMaxSoundEvents=128,kMaxSeams=2048,kMaxSheets=48; // a blast breaks up to forty windows of a street
struct SoundEvent { std::uint32_t id; V3 position; float speed,mass; unsigned kind; }; // impact=1, split=2, water=3
constexpr unsigned kMostLooks=6000; // triangles of one model
struct Motion { V3 position,velocity,spin; };
enum DamageKind : unsigned { Bullet=1,Blast=2,SourceBody=4,Fall=8,Melee=16 };
enum CollisionTarget : unsigned { Objects=1,Ragdolls=2,Players=4,NPCs=8,Feet=16 }; // feet: soles alone, of whoever walks
struct DamageEvent { std::uint32_t id; float energy; unsigned kinds; };
struct SceneBody {
  std::uint32_t key=0;
  V3 position,angles,half,velocity;
  float mass=85;
  std::vector<Hull> convexes; // optional: supplied only on creation/physics-shape replacement
  unsigned kind=Objects;
  std::uint32_t looks=0; // what one sees of it (add_looks), or 0
  std::uint32_t thing=0; // loose glass may come to rest on it: a number that stays with it as long as it is there; else 0
};
struct Region { V3 minimum,maximum; };
// A pane of tempered glass that has just been struck (sheet.h). origin and angles: its own place in the world.
struct SheetInfo {
  std::vector<P2> outline;V3 origin,angles;Blow blow;
  float thickness=1,drawn=.5f;  // drawn: from its middle to its face
  unsigned tint=0,dice=0;       // the colour of its glass; how many dice all of it becomes
  std::uint32_t seed=1;
  float swell=1;                // how much larger than usual a die is: the glass of a large front is thick
};
struct Fragment { std::uint32_t id=0; Hull polygon; float thickness=1; V3 position,angles,velocity,spin; };
struct Stats {
  unsigned live=0, awake=0, statics=0, models=0, workers=0, substeps=0, brushes=0, skipped_brushes=0;
  unsigned refused_brushes=0, refused_convexes=0, refused_meshes=0, skipped_props=0;
  unsigned contact_overflows=0, manifold_overflows=0, pair_overflows=0, constraint_overflows=0;
  std::size_t temp_reserved_bytes=0,temp_peak_bytes=0;
  unsigned pose_visits=0;
  unsigned scene_bodies=0,scene_moves=0,scene_cooks=0,damage_dropped=0,ray_hits=0,splits=0;
  unsigned scene_sweeps=0,scene_sweep_hits=0,scene_sweep_limited=0;
  unsigned melee_hits=0,melee_limited=0;
  unsigned sound_events=0,sound_dropped=0,water_volumes=0,water_tests=0,water_applied=0,water_entries=0;
  unsigned overlap_suppressed=0;
  double water_ms=0,grain_ms=0,grain_draw_ms=0;
  unsigned grains_awake=0,grains_lying=0,grains_carried=0,grain_squares=0,grain_refused=0,plates=0;
  bool interaction=false;
  unsigned collision_flags=Objects|Ragdolls;
  double step_ms=0, dropped_seconds=0;
  bool ready=false,busy=false;
};
class World {
public:
  explicit World(unsigned budget,float gravity=600);
  ~World();
  World(const World&)=delete;
  World& operator=(const World&)=delete;
  // All positions, angles, speeds use Source units/degrees. Conversion occurs inside World.
  std::vector<StaticProp> load_map(std::span<const std::uint8_t> bytes);
  void begin_load(std::vector<std::uint8_t> bytes);
  bool poll_load(std::vector<StaticProp>& props);
  bool add_model(const std::string& name,const std::vector<Hull>& convexes);
  bool add_prop(const std::string& model,V3 position,V3 angles,float scale=1);
  void finish();
  void begin_finish();
  bool poll_finish();
  std::uint32_t spawn(const Hull& hull,V3 position,V3 angles,V3 velocity,V3 spin,float minimum_size=4);
  // A pane of tempered glass comes down: it is worked out, hung in its frame and let go with the next steps, on their thread. Its plates are
  // no pieces: nobody is told of them; they are drawn here, and dice in the end. False: there is no room for it, or nothing to draw it with.
  bool sheet(SheetInfo info);
  unsigned plates() const;
  std::uint32_t spawn_group(const std::vector<Hull>& hulls,V3 position,V3 angles,V3 velocity,V3 spin);
  bool remove(std::uint32_t id);
  void clear(); // pieces only; retain the imported map
  void impulse(V3 origin,float radius,float speed);
  void set_collide(bool enabled);
  void set_gravity(float gravity);
  void set_interaction(bool enabled);
  void set_collision_flags(unsigned flags);
  unsigned sync_bodies(const std::vector<SceneBody>& bodies,double sample_dt);
  std::vector<Region> regions(V3 focus={}) const;
  std::vector<DamageEvent> take_damage();
  void set_sounds(bool enabled);
  std::vector<SoundEvent> take_sounds();
  Motion motion(std::uint32_t id) const;
  std::uint32_t ray(V3 from,V3 to,float energy,float speed);
  unsigned melee(V3 from,V3 to,float energy,float speed,float radius);
  std::vector<Fragment> split(std::uint32_t id,float minimum_size,unsigned maximum=6);
  bool can_split(std::uint32_t id,float minimum_size) const;
  // Loose glass (grains.h): it is stepped after the pieces, on the same thread, and meets the map and the mirrors they meet.
  bool grains_open(const std::wstring& pictures,std::string& why); // draws it through the path tracer from then on
  // C++ tests and pictures without the game only, never the game's Lua: steps it without the path tracer, and what it would show.
  void grains_offline();
  std::vector<V3> grain_places(bool moving=false) const;
  void grains_shown(std::vector<Grains::Square>& squares,GrainMesh& moving);
  std::vector<PlateShown> take_plates();
  void grains_add(std::span<const Grain> grains);
  void grains_view(V3 eye,float life,unsigned most,float give);
  void shed(std::uint32_t id,unsigned count,float apart); // splinters from a piece's edges, with its motion
  // What one sees of a model: the corners of its triangles, three by three, in its own frame. False: there is no room for more.
  bool add_looks(std::uint32_t id,std::vector<V3> corners);
  void grains_lost(std::span<const std::uint32_t> things); // these are no longer there: what lay on them falls
  std::vector<GrainEvent> take_grain_events();
  bool grains_busy() const;
  Pose scene_pose(std::uint32_t key) const; // read-only; also proves one-way motion in tests
  void step(double dt);
  // C++ tests only (never exposed to the game Lua API): the wall-clock limit for catch-up substeps,
  // 4 ms by default. 0 drops every catch-up step and 1000 runs them all, so tests never race the clock.
  void set_catch_up_budget(double milliseconds);
  void begin_step(double dt);
  bool poll_step();
  std::span<const Pose> poses(); // awake pieces + one final pose per sleep transition, reused storage
  bool sleeping(std::uint32_t id) const;
  Stats stats() const;
  bool busy() const;
private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
  std::future<std::vector<StaticProp>> loading_;
  std::future<void> finishing_,stepping_;
  Stats snapshot_;
  // Requested only by the destructor: an import still running stops at its next bounded unit, so
  // Shutdown, Init and module close never wait for the rest of a map (R19).
  std::stop_source stop_;
  Impl& idle() const;
  std::vector<StaticProp> load_impl(std::span<const std::uint8_t> bytes,std::stop_token stop);
  void finish_impl();
  void step_impl(double dt);
};
}
