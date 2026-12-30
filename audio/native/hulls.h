#pragma once
// The convex hulls of a prop, out of its .phy file: what the game's physics collide with. The hulls of the first solid only; the parts of a ragdoll hang
// on bones, and nobody asks for those.
#include "scene.h"

#include <cstdint>
#include <memory>
#include <span>
#include <string>
#include <vector>

namespace nl::audio {

struct Hulls {
  std::vector<std::vector<Face>> bodies;  // each with the prop's one material
  std::vector<Box> boxes;
  std::string surface;                    // the surface property its text names
};
// Nothing but an empty answer for a file that makes no sense.
Hulls read_hulls(std::span<const std::uint8_t> phy);

// Closes hulls into a shape of a material (Matter::count: by the file's own word, else generic).
std::shared_ptr<const Bodies> shape_of(const Hulls& hulls, Matter matter = Matter::count);

// The three axes (forward, left, up) of the game's pitch, yaw and roll in degrees.
void axes_of(V3 angles, V3 axis[3]);

}  // namespace nl::audio
