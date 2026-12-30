#pragma once
// The parts of a compiled map (VBSP 19 to 21) that sound meets. Whoever has the file reads the stretches named here and hands them in; the rest of the
// file (light, pictures, the packed files) is never asked for. Works on bytes only.
#include "vec.h"

#include <cstddef>
#include <cstdint>
#include <map>
#include <span>
#include <stdexcept>
#include <stop_token>
#include <string>
#include <vector>

namespace nl::audio {

struct MapError : std::runtime_error {
  using std::runtime_error::runtime_error;
};

struct MapSide {
  V3 n;
  float d = 0;
  int texture = -1;  // into MapGeometry::textures; -1: one of the tools' textures, which have no look
  bool sky = false;
};
struct MapBrush {
  std::uint32_t first = 0, count = 0;  // of MapGeometry::sides
  bool water = false;
};
struct MapTriangle {
  V3 a, b, c;
  int texture = -1;
};
struct MapProp {
  int model = 0;
  V3 origin, angles;
  float scale = 1;
};
struct MapGeometry {
  std::vector<std::string> textures;
  std::vector<MapSide> sides;
  std::vector<std::vector<MapBrush>> models;  // [0] the world, [k] the brushes of the entities that use "*k"
  std::vector<MapTriangle> triangles;         // terrain
  std::vector<std::string> prop_models;
  std::vector<MapProp> props;
  unsigned skipped = 0;  // brushes and props that made no sense
};

class MapFile {
 public:
  explicit MapFile(std::size_t size);
  struct Range {
    std::size_t offset, length;
  };
  // What to read next, in the order of the file; nothing: all of it is here. Every answer has to be fed before the next question.
  std::vector<Range> needs();
  void feed(std::size_t offset, std::span<const std::uint8_t> bytes);
  std::size_t held() const { return held_; }
  // Any thread. Throws MapError when the file is not what it says, or when it was asked to stop.
  MapGeometry read(const std::stop_token& stop) const;

 private:
  using Bytes = std::vector<std::uint8_t>;
  struct Lump {
    std::size_t offset = 0, length = 0, expanded = 0;
    unsigned version = 0;
  };
  Bytes gather(std::size_t offset, std::size_t length) const;
  Bytes lump(unsigned index) const;
  std::size_t size_, held_ = 0;
  int phase_ = 0;
  Lump lumps_[64];
  std::map<std::size_t, Bytes> pieces_;
};

}  // namespace nl::audio
