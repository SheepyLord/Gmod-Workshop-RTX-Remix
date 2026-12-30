#pragma once
// Liquid blood's place in this module (blood_lua.cpp and the other blood files; the add-on's nlfluid/blood.lua).
namespace GarrysMod::Lua {
class ILuaBase;
}

namespace nl::fluid {

// Puts its functions into the module's table, which is on top of the stack, and leaves the stack as it was. Lua is the client's.
void open_blood(GarrysMod::Lua::ILuaBase* LUA);
// The client's Lua goes away: nothing of blood is left, in the renderer neither.
void close_blood();

}  // namespace nl::fluid
