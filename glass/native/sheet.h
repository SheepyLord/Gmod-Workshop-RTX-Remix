#pragma once
#include "grains.h"

namespace nl::glass {
// A pane of tempered glass that lets go (ADR 0568): the plates of dice it comes down in, what each of them hangs on, and what they look like.
// Worked out in the pane's own plane: x along it, y up it, z out of its front. Pure geometry: no engine, no physics library.
struct P2 { float x=0,y=0; };
struct Blow {
  P2 at;V3 push{0,0,1};   // where it was struck and which way (a unit vector), in the pane's own axes
  float speed=300;        // of what struck it
  bool sharp=false;       // a bullet, not a body
  std::array<std::array<float,3>,16> parts{};unsigned count=0; // of what came through: the middle and the radius of each part
};
constexpr int kFrame=-1;
struct Plate {
  std::vector<P2> outline; // convex, counterclockwise
  std::vector<int> beside; // what stood behind each of its edges: another plate, or the frame
  P2 middle;float area=0,gap=0; // gap: how far it was from what struck it
};
constexpr unsigned kMostPlates=320;
// Clumps as they fall out of a real pane, smaller by the blow. Empty for an outline that is not a convex pane.
std::vector<Plate> crack(std::span<const P2> outline,const Blow& blow,unsigned wanted,std::uint32_t seed);
// Takes a corner off: answers it, and leaves the rest in the plate. Empty when it is too small for that.
std::vector<P2> crumble(Plate& plate,std::uint32_t seed);
// Its two faces and its broken edge, about its middle. The outline runs from die to die, and two neighbours part along the same line. Each shows a
// part of the web's picture of its own, turned its own way (seed), so that nothing repeats over the pane.
void draw_plate(const Plate& plate,float half,std::uint32_t seed,GrainMesh& faces,GrainMesh& edge);
// A plate of it as it is to be shown: its new look, if that changed, and where it is (rows of a 3 x 4 matrix).
struct PlateShown { std::uint64_t key=0;unsigned tint=0;bool gone=false,changed=false;GrainMesh faces,edge;std::array<float,12> place{}; };
}
