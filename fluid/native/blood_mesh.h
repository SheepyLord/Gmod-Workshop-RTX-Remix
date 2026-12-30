#pragma once
// The surface of liquid blood: one closed skin round each drop and each thread, flat domes and films where it lies on something, smooth normals, and for each
// corner where it was in the picture before. No engine and no renderer in here.
#include "blood.h"

#include <array>
#include <cstdint>
#include <memory>
#include <vector>

namespace nl::fluid::blood {

constexpr unsigned kMostTriangles = 20000;  // of a picture

// Laid out like the renderer's own vertex (remixapi_HardcodedVertex), whose spare bytes 48 to 59 are where a moving one was in the picture before.
struct Corner {
  float position[3], normal[3], texcoord[2];
  std::uint32_t color = 0xffffffff, spare[3] = {};
  float before[3] = {};
  std::uint32_t last = 0;
};
static_assert(sizeof(Corner) == 64);

struct Mesh {
  struct Part {  // the faces of one colour, with corners of their own, which they count from the first of them
    std::uint8_t colour = 0;
    unsigned first = 0, count = 0, first_corner = 0, corners = 0;
  };
  // Larger than what is used: they only grow, so that a picture takes no memory.
  std::vector<Corner> corners;
  std::vector<std::uint32_t> faces;  // three corners each, clockwise seen from outside: the renderer's front
  unsigned corner_count = 0, face_count = 0;
  std::array<Part, kMostColours> parts;
  unsigned part_count = 0;
  void clear() { corner_count = face_count = part_count = 0; }
  bool empty() const { return face_count == 0; }
  unsigned triangles() const { return face_count / 3; }
};

struct Look {
  Vec eye;
  float pixels = 960;  // how many a unit takes that is one unit away
};

class Surface {
 public:
  Surface();
  // All that flies, runs, hangs or still spreads.
  void draw(Blood& blood, const Look& look, Mesh& out);
  // What lies, until something about it changes (Blood::changed).
  void still(Blood& blood, const Look& view, Mesh& out);

 private:
  struct Frame {  // the direction from which the corners of a ring are counted, now and in the picture before
    Vec now, before;
    bool set = false;
  };
  void shapes(const Blood& blood, const Look& look);
  unsigned rings(const Blood& blood, unsigned head, float finer, float& thick) const;
  void thread(Blood& blood, unsigned head, float finer, Mesh& out);
  void ring(const Shape& now, const Shape& before, unsigned side, float u, float sign, unsigned round, Frame& frame, Mesh& out);
  void pole(const Shape& now, const Shape& before, unsigned side, Mesh& out);
  void join(unsigned from, unsigned to, unsigned round, Mesh& out);
  void dome(Pool& pool, const Look& look, bool lies, Mesh& out);
  static void film(const Pool& pool, bool lies, Mesh& out);
  static unsigned cost(const Pool& pool, const Look& look);
  static void need(Mesh& out, unsigned corners, unsigned faces);
  static void begin(Mesh& out, unsigned colour);
  static void close(Mesh& out);

  struct Work {
    std::array<Shape, kMostDrops> now;
    std::array<Vec, kMostDrops> at, along;
    std::array<float, kMostDrops> length, even, grow, pixels;  // to the next one; radius of an even thread; how much larger it is drawn; its radius on the screen
  };
  std::unique_ptr<Work> work_;
  std::array<std::array<float, 4>, 5> caps_{};     // rings of a round end, by their number
  std::array<std::array<float, 3>, 4> between_{};  // rings from a middle to a neck
  std::array<std::array<std::array<float, 2>, 40>, 41> circle_;  // cosine and sine, for so many corners
  std::array<float, 41> fat_;                                   // by how much a polygon is larger than its circle, to be as large in area
  double drawn_ = 0;
};

}  // namespace nl::fluid::blood
