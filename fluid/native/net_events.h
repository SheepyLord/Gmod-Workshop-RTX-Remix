#pragma once
// What blows up. Grenades, barrels, rockets and env_explosion send the temporary entity CTEExplosion, and the client draws it: no Lua sees anything of it.
// The engine asks a class for such an entity, fills it from the network, and then tells it to do its work (IClientNetworkable, Source SDK 2013). This file
// puts an object of its own in between that hands every call on to the game's and, once the entity is filled, notes where and how large it is. The game's
// explosion goes on as it always did; the renderer leaves its sprites out while it simulates the blast.
#include "net_tables.h"

#include <cstdint>
#include <span>

namespace nl::fluid::net_events {

enum class Kind : std::uint8_t { Explosion, Concussion, Smoke, Dust, WorldDecal };
struct Event {
  Kind kind = Kind::Explosion;
  Vec origin;
  Vec normal;           // or the way it goes; 0, 0, 0 where the game does not say
  float scale = 0;      // of an explosion its fireball's (0: it has none); of a puff its size
  float magnitude = 0;  // of dust its speed
  float radius = 0;     // as far as it hurts
  int flags = 0;        // TE_EXPLFLAG_*
  int material = 0;     // of the ground, one letter; 0 where the game does not say
};
constexpr std::size_t kMostWaiting = 32;

// The client's module. Nothing happens when it is not recognised: `why` then says so.
bool open(HMODULE client, const char*& why) noexcept;
// Every pointer goes back that is still ours. If somebody else took one over after us, this module has to stay in memory and only hands on.
void close() noexcept;
bool is_open() noexcept;

// Independently requested, on the game thread only. True means a matching blood decal was already placed.
using WorldBlood = bool (*)(Vec position, int index) noexcept;
bool on_world_blood(HMODULE client, WorldBlood callback, const char*& why) noexcept;

// Called after an event has come in, on the game's main thread, from within the engine's own handling of it.
using Arrived = void (*)() noexcept;
void on_arrival(Arrived tell) noexcept;
// What came since the last time, the oldest first. At most kMostWaiting; more are dropped and counted.
std::size_t take(std::span<Event> out) noexcept;
std::uint64_t dropped() noexcept;

}  // namespace nl::fluid::net_events
