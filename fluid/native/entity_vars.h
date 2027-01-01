#pragma once
// The variables that a server sends for an entity, by their names in the game's own tables: how large a fire is, whether a chimney smokes just now, what
// attaches a flame to a thing. Lua knows none of them. Read only, on the game's main thread, from the client's entity list (VClientEntityList003).
#include "net_tables.h"

#include <span>
#include <string_view>

namespace nl::fluid::entity_vars {

struct Found {
  std::string_view class_name;            // the network's: CFireSmoke
  std::span<const Variable> variables;    // of the class; good until close()
  const void* object = nullptr;           // to read() them from, now
  const char* effect = nullptr;           // of a CParticleSystem the name of what it shows, when that is known
};

// client.dll and engine.dll. The second may be missing: then no particle system has a name.
bool open(HMODULE client, HMODULE engine, const char*& why) noexcept;
void close() noexcept;
bool is_open() noexcept;
// Exact installed game blood subrects only. Positive is human, negative is alien, zero is unknown.
int blood_decal(int index) noexcept;
// False: there is no such entity just now, it is one that the server never sent, or something about it is not as it should be (`why`).
bool look(int index, Found& out, const char*& why) noexcept;

}  // namespace nl::fluid::entity_vars
