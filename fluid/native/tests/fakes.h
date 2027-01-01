#pragma once
// What the stand-ins of the game's DLLs and of the renderer share with the test that loads them (test_fluid.cpp).
#include <rtx_fluid_api.h>

#include <cstddef>
#include <cstdint>

namespace fake {

// The temporary entities as the server sends them; which: the class's place in the client's list.
enum { kExplosion, kConcussion, kSmoke, kDust, kEvents, kWorldDecal = 6 };
struct WorldDecal {
  std::uint8_t before[0x20];
  float origin[3];
  int index;
};
struct Explosion {
  std::uint8_t before[0x20];
  float origin[3];
  float unused;
  float scale;
  int flags, radius, magnitude;
};
struct Concussion {
  std::uint8_t before[0x20];
  float origin[3];
  float unused;
  float normal[3];
  float scale;
  int radius, magnitude;
};
struct Smoke {
  std::uint8_t before[0x20];
  float origin[3];
  int model;
  float scale;
  int rate;
};
struct Dust {
  std::uint8_t before[0x20];
  float origin[3];
  float unused;
  float size, speed;
  float direction[3];
};

// In client.dll. nl_fire does what the engine does with such an entity: asks its class for one, fills it, tells it.
using Fire = int (*)(int which, const void* data, std::size_t size);
using Count = int (*)(int which);                    // nl_drawn: how many of them the game has drawn itself
using Last = const void* (*)(int which);             // nl_last: and with which numbers
using Function = void* (*)(int which, void* other);  // nl_function: what the class calls now; other: somebody puts his own there
using Put = void (*)(int index, void* networkable);  // nl_put: an entity
using Create = void* (*)(const char* name, int* code);
// The entities that are there from the start.
enum { kFire = 40, kParticles = 41, kForeign = 42, kStrange = 43 };

// In d3d9.dll.
struct Calls {
  int sources, ended, blasts, bodies, sprites, clears;
  std::uint32_t id;
  rtxfluid_Source source;
  rtxfluid_Blast blast;
  rtxfluid_Body body[RTXFLUID_MAX_BODIES];
  std::uint32_t body_count;
  std::uint64_t sprite[RTXFLUID_MAX_SPRITES];
  std::uint32_t sprite_count;
  int answer;  // what every call answers
};
using Calls_ = Calls* (*)();  // nl_calls

}  // namespace fake
