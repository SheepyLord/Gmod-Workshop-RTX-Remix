#pragma once
#include "geometry.h"
#include <array>
#include <cstdint>
#include <span>
#include <unordered_map>
#include <vector>

namespace nl::glass {
// Loose glass too small for a body of its own (ADR 0568): the dice of tempered glass, splinters, flakes. Each is a point with
// a size and a turn that falls, bounces, rolls and comes to rest; where many lie they stand on one another. Whatever moves among
// them pushes them aside, and they lie where they came to rest. Lying ones are still meshes, one for each square of floor; those
// that move are one mesh a frame, which knows where each of them was in the frame before.
// Source units, seconds; no engine, Lua or physics library in here. One thread at a time.
constexpr unsigned kMostAwake=3072,kMostLying=24576;
constexpr int kSquare=16; // units along a square of floor, and its cells of one unit

enum class GrainShape : std::uint8_t { Die, Flake };
struct Grain {
  V3 position,velocity;
  float size=.2f;          // half an edge of a die; of a flake, half its width
  GrainShape shape=GrainShape::Die;
  std::uint8_t look=1;     // which strip of the picture: 1 white, 2 green in its depth, 3 a mirror, 4 glitter
  float longer=1;          // of a flake: how much longer than wide
  float gone=0;            // powder: seconds until it is gone; 0 for what falls to the floor
};
struct Turn { // a unit quaternion
  float x=0,y=0,z=0,w=1;
  Turn operator*(const Turn& b) const {
    return {w*b.x+x*b.w+y*b.z-z*b.y,w*b.y-x*b.z+y*b.w+z*b.x,w*b.z+x*b.y-y*b.x+z*b.w,w*b.w-x*b.x-y*b.y-z*b.z};
  }
  Turn conjugated() const { return {-x,-y,-z,w}; }
  V3 operator()(V3 v) const {
    const V3 q{x,y,z};const V3 t=q.cross(v)*2;return v+t*w+q.cross(t);
  }
  Turn unit() const { const float l=1/std::sqrt(std::max(1e-12f,x*x+y*y+z*z+w*w));return {x*l,y*l,z*l,w*l}; }
  static Turn about(V3 axis,float angle) {
    const float l=axis.length();if(l<1e-6f)return {};
    const float s=std::sin(angle*.5f)/l;return {axis.x*s,axis.y*s,axis.z*s,std::cos(angle*.5f)};
  }
};
struct Floor { float z=0; V3 normal{0,0,1}; bool inside=false; }; // inside: the point itself is within something solid
struct Wall { float share=1; V3 normal; }; // how much of a way is free, and what ends it
// A convex part of something that moves among them: planes in its own frame (normal.dot(p) <= distance), turned and placed.
struct Solid {
  std::uint32_t key=0;
  V3 position,velocity,spin; // spin: radians a second
  Turn turn;
  std::span<const Plane> planes;
  V3 lo,hi;                  // its bounds in the world
  float mass=1;
  bool foot=false;           // one of somebody's soles: its strides are told as kicks, everything else ploughs
  std::uint32_t thing=0;     // a number that stays with whatever this is a part of, where grains may come to rest on it; else 0
  unsigned frame=0;          // another one when its planes are told in another frame than before
  std::uint32_t looks=0;     // what one sees of it, where that is known: grains lie on this and not on its planes, which are a guess at it
};
// What the grains ask of the world around them; answered on the thread that steps them.
struct Surroundings {
  virtual ~Surroundings()=default;
  virtual bool floor(V3 from,float depth,Floor& out)=0; // the first floor below a point
  virtual Wall wall(V3 from,V3 way)=0;
  virtual bool water(V3)=0;
  virtual bool seen(const Solid&,V3,float,Floor&) { return false; } // the first surface that one sees of a thing below a point
  virtual Wall side(const Solid&,V3,V3) { return {}; }              // and the first on a way
};
struct GrainEvent { unsigned kind=0; V3 position; float count=0,mass=0; std::uint32_t key=0; }; // 1 kick, 2 plough, 3 spray
// Laid out like the renderer's own vertex (remixapi_HardcodedVertex), whose spare bytes 48 to 59 are where a moving one was.
struct GrainVertex {
  float position[3],normal[3],texcoord[2];
  std::uint32_t color=0xffffffff,spare[3]={};
  float previous[3]={};
  std::uint32_t last=0;
};
static_assert(sizeof(GrainVertex)==64);
struct GrainMesh {
  std::vector<GrainVertex> vertices;
  std::vector<std::uint32_t> indices,clear_ones,thin_ones; // glass one sees through: dice, closed bodies; splinters, one thin sheet each
  void clear() { vertices.clear();indices.clear();clear_ones.clear();thin_ones.clear(); }
  bool empty() const { return indices.empty() && clear_ones.empty() && thin_ones.empty(); }
};

class Grains {
public:
  // The world's own numbers.
  void set_gravity(float units) { gravity_=units; }
  void set_life(float seconds) { life_=seconds; }     // 0 keeps them
  void set_give(float share) { give_=share; }         // how readily they give way: 1 as made, 0 not at all
  void set_most(unsigned lying);                      // at most kMostLying
  void look_from(V3 eye) { eye_=eye; }
  void add(const Grain& g);
  // A plate of glass (its corners counterclockwise in its own plane) becomes dice where it is: count of them over its face, each going on
  // with the plate's motion at its place, and flung apart by `apart` units a second.
  void shatter(std::span<const V3> corners,V3 position,Turn turn,V3 velocity,V3 spin,unsigned count,float apart,float swell=1);
  // Splinters and flakes that a shard of window glass sheds from its broken edges as it leaves.
  void shed(std::span<const V3> corners,V3 position,Turn turn,V3 velocity,V3 spin,unsigned count,float apart);
  // A bullet or a blow that ends among them (from where it came), and a blast.
  void strike(V3 from,V3 at,float radius,float speed);
  void blast(V3 origin,float radius,float speed);
  void step(float dt,Surroundings& around,std::span<const Solid> solids);
  void rest(float seconds); // nothing stirs: they only grow old
  void clear();
  unsigned awake() const { return static_cast<unsigned>(awake_.size()); }
  unsigned lying() const { return lying_; }
  // Something moves, waits to lie down for good or to be drawn: another step is wanted.
  bool busy() const { return !awake_.empty() || !blasts_.empty() || !laid_.empty() || unbaked_>0 || changed_; }
  // Something they lay on is no longer there: they fall.
  void lost(std::uint32_t thing);
  void lose_all() { for(auto& [k,b]:bearers_)b.drops=changed_=true; }
  unsigned carried() const; // how many of those that lie do so on things
  std::vector<GrainEvent> take_events();
  // As heard: that many come down there at once.
  void tell(V3 at,float count) { if(count>=1 && events_.size()<32)events_.push_back({3,at,count,0,0}); }
  // Whether any lie within reach of a box; its heaps' height at a place.
  bool near(V3 lo,V3 hi) const;
  float height(float x,float y,float z) const;
  std::pair<V3,V3> bounds() const;
  std::vector<V3> places(bool moving=false) const; // for tests: where each lies, or is on its way
  template<class F> void each(F&& square) const { // the squares where any lie: their corners
    for(const auto& [k,p]:plots_)if(!p.empty())
      square(V3{static_cast<float>(p.x*kSquare),static_cast<float>(p.y*kSquare),p.lo},V3{static_cast<float>((p.x+1)*kSquare),static_cast<float>((p.y+1)*kSquare),p.hi});
    for(const auto& [k,b]:bearers_)if(!b.rest.empty())square(b.middle()-V3{b.reach,b.reach,b.reach},b.middle()+V3{b.reach,b.reach,b.reach});
  }
  // Drawing. What has changed since the last call: squares whose still mesh is another one (empty: none is left), those that only gained
  // something first. `moving` is everything else, for this frame alone.
  struct Square { std::uint64_t key; GrainMesh mesh; bool lost; }; // key: of a square or a quarter of one
  void draw(std::vector<Square>& squares,GrainMesh& moving);
  // What lies on things: a mesh for each of them, in that thing's own frame, and where it is now: rows of three, the fourth its place.
  struct Load { std::uint32_t thing=0;bool gone=false,changed=false,lost=false;GrainMesh mesh;std::array<float,12> place{}; };
  void draw_loads(std::vector<Load>& loads,GrainMesh& moving); // after draw: adds to what moves

private:
  struct Awake {
    V3 p,v,w;
    Turn q;
    V3 seen;Turn seen_q;  // as it was drawn last
    float size=.2f,longer=1,still=0,free=0,age=0,high=.2f,gone=0,below=-1e9f; // below: the floor under it a step ago
    std::uint32_t seed=0;
    GrainShape shape=GrainShape::Die;
    std::uint8_t look=1,hops=0;
    bool fresh=true,edge=false,off=false; // edge: one runs through the four units it is in; off: over an edge, it asks for the floor under itself and not for that of its four units
  };
  struct Rest {
    V3 p;                 // the middle
    Turn q;               // as it came to rest
    float size=.2f,longer=1,floor=0,born=0;
    std::uint32_t seed=0;
    GrainShape shape=GrainShape::Die;
    std::uint8_t look=1;
  };
  struct Quarter {
    std::vector<Rest> rest;
    unsigned baked=0;     // the first ones are in a still mesh, the others in the moving one until that is made anew
    float built=-1;
    bool lost=false,shown=false; // one of those it shows has gone; it has a mesh of its own
  };
  // A square of floor. While it lies in peace it is one mesh, or part of the one that all thinly strewn squares of sixteen share; where
  // something moves it is four, so that a step costs the corners of a quarter.
  enum class Shown : std::uint8_t { Quarters, Whole, Strewn };
  struct Plot {
    int x=0,y=0,z=0;
    std::array<Quarter,4> parts;
    std::array<float,kSquare*kSquare> heap{};
    float lo=1e9f,hi=-1e9f,stirred=-9;
    bool stacked=true;Shown shown=Shown::Quarters;
    std::size_t count() const { return parts[0].rest.size()+parts[1].rest.size()+parts[2].rest.size()+parts[3].rest.size(); }
    bool empty() const { return parts[0].rest.empty() && parts[1].rest.empty() && parts[2].rest.empty() && parts[3].rest.empty(); }
  };
  struct Block { std::vector<std::uint64_t> plots;bool dirty=false,lost=false; };
  // Something that stands there, or moves slowly, and what lies on it: places and turns in its own frame, so that they go where it goes.
  struct Bearer {
    V3 position,velocity,spin;Turn turn;unsigned frame=0;std::uint32_t looks=0;
    V3 up,east,north,centre;float reach=0;            // what was up on it when the first came to lie there; a ball round all of them
    std::vector<Rest> rest;std::unordered_map<std::uint64_t,float> heap;
    std::size_t baked=0;float built=-9;
    bool drops=false,lost=false,shown=false,moved=true,stacked=true;
    V3 middle() const { return position+turn(centre); }
    std::uint64_t cell(V3 local) const;
  };
  struct Top { float z=-1e9f;V3 normal{0,0,1};const Solid* on=nullptr; }; // the highest thing under a place
  static bool under(Surroundings& around,std::span<const Solid> solids,V3 from,float to,Top& top);
  void carry(float dt,std::span<const Solid> solids);
  void lie_on(Awake& g,const Solid& s,float floor,float heap);
  float height_on(const Solid& s,V3 at) const;
  Awake* wake(Bearer& bearer,std::size_t index,V3 velocity);
  void settle(Bearer& bearer);
  void rebase(Bearer& bearer,const Solid& s);
  static std::uint64_t block(const Plot& p) { return key(p.x>>2,p.y>>2,p.z); }
  struct Level { float floor=0,top=0; V3 normal{0,0,1}; bool there=false,uneven=false,inside=false; float asked=0; }; // uneven: an edge runs through its four units
  struct Wave { V3 origin; float radius=0,speed=0,born=0,reached=0; };

  static std::uint64_t key(int x,int y,int z);
  Plot& plot(int x,int y,int z);
  Plot* find(float x,float y,float z);
  const Plot* find(float x,float y,float z) const;
  Level level(float x,float y,float z,Surroundings& around);
  float random() { seed_^=seed_<<13;seed_^=seed_>>17;seed_^=seed_<<5;return static_cast<float>(seed_>>8)*(1.0f/16777216); }
  V3 anywhere() { return {random()*2-1,random()*2-1,random()*2-1}; }
  static float tall(const Rest& r);
  static float tall(GrainShape shape,float size,std::uint32_t seed);
  Awake* wake(Plot& plot,Quarter& part,std::size_t index,V3 velocity);
  void lie(Awake& g,float floor);
  void restack(Plot& plot);
  bool meet(const Solid& s,V3& p,V3& v,float size,bool fresh);
  void disturb(const Solid& s);
  bool sweep(Wave& wave);
  void age();
  void forget(Plot& plot,Quarter& part,std::size_t index);
  void bake(const Plot& plot,const Quarter& part,GrainMesh& mesh) const;
  // Every grain that lies: f(plot, part, index) for the last of a part first, so that it may take that one out; false ends it.
  template<class F> void every(Plot& p,F&& f) {
    for(auto& part:p.parts)for(std::size_t i=part.rest.size();i-->0;)if(!f(part,i))return;
  }

  std::vector<Awake> awake_,laid_; // laid: there is no room for them in the air, they lie down where they are
  std::unordered_map<std::uint64_t,Plot> plots_;
  std::unordered_map<std::uint64_t,Block> blocks_;
  std::unordered_map<std::uint32_t,Bearer> bearers_;
  std::vector<std::uint32_t> unloaded_; // things whose last grain went
  std::unordered_map<std::uint64_t,std::array<Level,3>> levels_;
  std::vector<Wave> blasts_;
  std::vector<GrainEvent> events_;
  std::vector<std::uint64_t> gone_; // squares whose last grain went
  std::uint32_t seed_=0x9e3779b9;
  float gravity_=600,life_=120,clock_=0,aged_=0,give_=1,frame_=0;
  unsigned lying_=0,most_=kMostLying,unbaked_=0,asked_=0,looked_=0;
  bool changed_=false;
  V3 eye_;
};
// One grain's corners, for tests: appends it to a mesh. previous: where and how it was in the frame before.
void draw_grain(GrainMesh& mesh,GrainShape shape,V3 p,Turn q,float size,float longer,std::uint8_t look,std::uint32_t seed,
  const V3* before=nullptr,const Turn* before_q=nullptr,bool resting=false);
}
