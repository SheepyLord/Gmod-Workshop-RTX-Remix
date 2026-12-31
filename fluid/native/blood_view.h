#pragma once
// Shows liquid blood through the path tracer's own interface (d3d9.dll's Remix API): one mesh a picture for all that moves, and one that stays for what lies.
// Nothing here touches the engine or its render thread: meshes and instances are handed over and taken up at the next picture. It needs the renderer of this
// package (rtxwater_CreateMovingMesh and the two calls beside it); without them open() says why and nothing is drawn.
#include "blood_mesh.h"

#include <cstdint>
#include <memory>

namespace nl::fluid::blood {

class View {
 public:
  View();
  ~View();
  View(const View&) = delete;
  View& operator=(const View&) = delete;

  bool open(const char*& why);
  bool opened() const;
  // The colour of thin blood, linear light, under the number that drops name it by.
  bool colour(unsigned number, Vec thin);  // true if a displayed material needs refreshing
  // rough: of its wet skin; deep: how much darker than thin blood it is, 0 to 1; through: how much light comes through from behind, 0 none.
  void style(float rough, float deep, float through);
  void moving(const Mesh& mesh);
  void lying(const Mesh& mesh);
  void hide();

  struct Stats {
    std::uint64_t meshes = 0, refused = 0;
    unsigned materials = 0;
  };
  Stats stats() const;

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

}  // namespace nl::fluid::blood
