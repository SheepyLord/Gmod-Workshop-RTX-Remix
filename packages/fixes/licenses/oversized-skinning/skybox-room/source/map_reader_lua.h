#pragma once

#include <memory>

namespace GarrysMod { namespace Lua { class ILuaBase; } }
namespace rtxmap { class Map; }

namespace RTXMapReader {

// Registers the global table RTXMapReader: the native half of the NikNaks fallback (ADR 0388). It reads the map
// through a Lua reader callback (GMod's own file system, so maps in add-ons and VPKs work), keeps one parsed map
// and answers the queries the RTX fixes' Lua makes of NikNaks when NikNaks is not loaded.
void RegisterLua(GarrysMod::Lua::ILuaBase* lua);

// What says where a place of a map is (rtxmap::Parts::Places), read through the reader function at stack index 2 as
// Load(size, reader) reads it. The loaded map stays as it is. Raises no Lua error; null with the reason in `why`.
std::shared_ptr<const rtxmap::Map> ReadPlaces(GarrysMod::Lua::ILuaBase* lua, double size, char (&why)[256]);

}
