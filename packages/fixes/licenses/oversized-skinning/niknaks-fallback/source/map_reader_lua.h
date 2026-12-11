#pragma once

namespace GarrysMod { namespace Lua { class ILuaBase; } }

namespace RTXMapReader {

// Registers the global table RTXMapReader: the native half of the NikNaks fallback (ADR 0388). It reads the map
// through a Lua reader callback (GMod's own file system, so maps in add-ons and VPKs work), keeps one parsed map
// and answers the queries the RTX fixes' Lua makes of NikNaks when NikNaks is not loaded.
void RegisterLua(GarrysMod::Lua::ILuaBase* lua);

}
