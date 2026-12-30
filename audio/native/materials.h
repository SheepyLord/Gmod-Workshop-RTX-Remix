#pragma once
// What surfaces do to sound: how much of it they swallow, how much they scatter and how much stays behind a wall of them.
#include "vec.h"

#include <cstdint>
#include <string_view>

namespace nl::audio {

enum class Matter : std::uint8_t {
  generic, concrete, brick, tile, rock, plaster, wood, metal, glass, plastic, carpet, cloth, dirt, grass, sand, gravel, snow, water, foliage, paper,
  ceiling, flesh, rubber, grate, sky, count
};

struct Material {
  const char* name;
  Bands absorbs;   // share of the energy that does not come back
  float scatters;  // share of what comes back that goes anywhere
  Bands loss;      // dB through 0.15 m of it
  float by_depth;  // how much of the 6 dB for twice the depth it really has: 1 for a massive wall, less for hollow things
};
const Material& material(Matter matter);

// The game's name of a surface property ("Metal_Box", "wood_furniture"), or the path of a texture when that says nothing.
Matter matter_of_surface(std::string_view property);   // Matter::count when the name is unknown
Matter matter_of_texture(std::string_view path);

// dB lost through a depth (metres) of a material.
Bands loss_through(Matter matter, float metres);

}  // namespace nl::audio
