#pragma once
// What the rays found out and the renderer plays. All loudness is a factor on the sound as it would be heard in the open at the same distance; directions
// are the map's; delays are samples behind the straight way.
#include "vec.h"

#include <array>

namespace nl::audio {

constexpr int kEarly = 10;   // reflections with a place of their own, for each sound
constexpr int kEchoes = 16;  // later ones, for the place the listener is in
constexpr int kSides = 20;   // the directions everything indirect comes from

struct Reflection {
  unsigned id = 0;  // the same surface from one round to the next; 0: none
  V3 direction;
  float delay = 0;
  Bands gain;
};

struct SoundAnswer {
  Bands direct = Bands::all(1);  // on the straight way: what is in sight, and what comes through the walls
  Bands bent;                    // round an edge
  V3 bent_direction{1, 0, 0};
  float bent_delay = 0;
  int early = 0;
  std::array<Reflection, kEarly> reflection{};
  Bands late;                    // into the room's tail
  float echo = 0;                // into the echoes, whose own gains are for a sound at one metre
  float seen = 1;                // for the settings page and the tests
};

struct RoomAnswer {
  Bands decay = Bands::all(.3f);      // seconds to a thousandth, for each band
  std::array<float, kSides> side{};   // share of the tail's power that comes from each side (sums to 1)
  int echoes = 0;
  std::array<Reflection, kEchoes> echo{};
  float open = 1;                     // share of the paths that leave for the sky
  bool known = false;
};

// The twenty directions, evenly spread, and how a direction is given to the three around it.
V3 side_direction(int side);
struct Pan {
  int side[3] = {0, 0, 0};
  float gain[3] = {1, 0, 0};  // amplitudes, their squares sum to 1
};
Pan pan_to_sides(V3 direction);

}  // namespace nl::audio
