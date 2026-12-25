#pragma once
#include "sheet.h"
#include <memory>
#include <string>

namespace nl::glass {
// Shows the grains through the path tracer's own interface (d3d9.dll's Remix API): one mesh a frame for those that move, a still
// one for each square of floor. Nothing here touches the engine or its render thread: meshes and instances are handed over and taken up
// at the next picture. Needs the renderer of this package (rtxwater_CreateMovingMesh and the two calls beside it); without
// it open() says why and nothing is drawn.
class GrainView {
public:
  GrainView();
  ~GrainView();
  GrainView(const GrainView&)=delete;
  GrainView& operator=(const GrainView&)=delete;
  // pictures: the folder with the glass part's textures.
  bool open(const std::wstring& pictures,std::string& why);
  bool opened() const;
  void show(Grains& grains); // on whichever thread steps them
  void show(std::span<const PlateShown> plates);
  void hide();
  struct Stats { unsigned squares=0,moving=0,plates=0; std::uint64_t meshes=0,refused=0; double ms=0; };
  Stats stats() const;
private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};
}
