#pragma once
// What sound meets: the map's brushes and the hulls of its props (convex, so the depth of a wall falls out of every ray), the triangles of its terrain,
// and things that move. Rays only; nothing here knows the game or Lua. A finished scene is never changed, so any thread may ask it.
#include "materials.h"
#include "vec.h"

#include <cstdint>
#include <memory>
#include <span>
#include <vector>

namespace nl::audio {

// A side of a convex body. Inside is where n.x <= d.
struct Face {
  V3 n;
  float d = 0;
  Matter matter = Matter::generic;
};
struct Box {
  V3 lo{1e30f, 1e30f, 1e30f}, hi{-1e30f, -1e30f, -1e30f};
  void grow(V3 p) { lo = min(lo, p), hi = max(hi, p); }
  void grow(const Box& b) { lo = min(lo, b.lo), hi = max(hi, b.hi); }
  bool empty() const { return lo.x > hi.x; }
};

struct Hit {
  float t = 0;       // units along the ray
  V3 normal;         // towards the ray's origin
  Matter matter = Matter::generic;
  unsigned thing = 0;  // of a thing that moves, else 0
  bool flat = true;    // a side of a body; terrain is not
};
struct Crossing {
  float from = 0, to = 0;
  Matter matter = Matter::generic;
};

// A bounding volume tree over boxes; what lies in them is the caller's.
class Tree {
 public:
  void build(std::span<const Box> boxes);
  bool empty() const { return nodes_.empty(); }
  // visit(item, reach) for every item whose box the ray meets nearer than reach; it may shorten reach, and ends the walk by returning true.
  template <class Visit>
  void walk(V3 origin, V3 direction, float reach, Visit&& visit) const;

 private:
  struct Node {
    V3 lo;
    std::uint32_t at;    // the first child (the second follows it), or the first item
    V3 hi;
    std::uint32_t count;  // items; 0: an inner node
  };
  std::vector<Node> nodes_;
  std::vector<std::uint32_t> items_;
};

// Convex bodies, their sides in groups of four for one look at a time.
class Bodies {
 public:
  // False when the sides do not close a body of any size worth hearing. `bounds` may be known already.
  bool add(std::span<const Face> faces, const Box* bounds = nullptr);
  int size() const { return static_cast<int>(bodies_.size()); }
  const Box& box(int i) const { return boxes_[static_cast<std::size_t>(i)]; }
  const std::vector<Box>& boxes() const { return boxes_; }
  // Where the ray goes in and out of a body (from may be negative: it starts inside).
  bool cross(int body, V3 origin, V3 direction, float reach, float& from, float& to) const;
  // By which side it went in at `from`.
  int side(int body, V3 origin, V3 direction, float from) const;
  const Face& face(int body, int side) const;
  Matter matter(int body) const;  // that of its first side
  bool contains(int body, V3 p) const;
  std::size_t bytes() const;

 private:
  struct Four {
    float x[4], y[4], z[4], d[4];
  };
  struct Body {
    std::uint32_t four, face;
    std::uint16_t fours, faces;
  };
  std::vector<Four> fours_;
  std::vector<Face> faces_;
  std::vector<Body> bodies_;
  std::vector<Box> boxes_;
};

// A door, a crate, a wardrobe: hulls in their own frame.
struct Thing {
  unsigned id = 0;
  std::shared_ptr<const Bodies> shape;
  V3 origin;
  V3 axis[3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}};  // forward, left, up
};
class Things {
 public:
  explicit Things(std::vector<Thing> things = {});
  bool empty() const { return things_.empty(); }
  std::size_t size() const { return things_.size(); }

 private:
  friend class World;
  std::vector<Thing> things_;
  Tree tree_;
};

class Scene {
 public:
  bool body(std::span<const Face> faces, const Box* bounds = nullptr) { return bodies_.add(faces, bounds); }
  void triangle(V3 a, V3 b, V3 c, Matter matter);
  void finish();
  const Box& bounds() const { return bounds_; }
  int bodies() const { return bodies_.size(); }
  int triangles() const { return static_cast<int>(triangles_.size()); }
  std::size_t bytes() const;

 private:
  friend class World;
  struct Triangle {
    V3 a, ab, ac, n;
    Matter matter;
  };
  Bodies bodies_;
  std::vector<Triangle> triangles_;
  Tree tree_;  // bodies first, then triangles
  Box bounds_;
};

// The map and what moves in it, as one. `ignore`: up to two things a ray goes through (the source itself, the listener's car).
class World {
 public:
  World() = default;
  World(std::shared_ptr<const Scene> scene, std::shared_ptr<const Things> things) : scene_(std::move(scene)), things_(std::move(things)) {}
  bool empty() const { return !scene_; }
  const Scene* scene() const { return scene_.get(); }

  // The nearest surface from outside. Bodies the ray starts in do not count.
  bool hit(V3 origin, V3 direction, float reach, Hit& out, unsigned ignore = 0) const;
  bool clear(V3 a, V3 b, unsigned ignore = 0) const;
  // What lies between two points, in order and joined where bodies overlap; at most `most`. Terrain counts as half a metre a skin.
  int between(V3 a, V3 b, Crossing* out, int most, unsigned ignore = 0) const;
  bool inside(V3 p) const;

 private:
  std::shared_ptr<const Scene> scene_;
  std::shared_ptr<const Things> things_;
};

}  // namespace nl::audio
