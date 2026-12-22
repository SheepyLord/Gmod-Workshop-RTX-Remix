// GPL-2.0, like the rest of the RTX fixes. The Lua side of skybox_room.h (the native loader's ADR 0457), apart from the
// engine: tests/skybox_room_lua_test.cpp runs it with a stand-in Lua whose reader raises errors.
#pragma once

#include <GarrysMod/Lua/Interface.h>

#include <cstdio>
#include <type_traits>

#include "map_reader_lua.h"
#include "skybox_room.h"

namespace SkyboxRoom {

// RTX_FindSkyboxRoom(size, reader): finds the rooms of the sky cameras in the loaded map's file and hands them to `take`,
// none when the map cannot be read. reader(offset, length) returns the file's bytes there, as for RTXMapReader.Load.
// Returns whether a room was found and what to say about it.
//
// The reader is Lua. An error in it ends its protected call, and the reading ends as a C++ exception that releases what
// was read (map_reader_lua.cpp, readMap); the reason becomes the text. This function raises an error itself only for
// its arguments, before it holds anything, and for the two results, when nothing is left that a Lua error would skip.
inline int FindFromLua(GarrysMod::Lua::ILuaBase* L, void (*take)(const Areas&)) {
    const double size = L->CheckNumber(1);
    L->CheckType(2, GarrysMod::Lua::Type::Function);
    char text[768] = "";
    Areas areas;
    static_assert(std::is_trivially_destructible_v<Areas>, "a Lua error would skip this destructor");
    try {
        char why[256] = "";
        const auto map = RTXMapReader::ReadPlaces(L, size, why);
        if (map) {
            const Rooms rooms = Find(*map);
            areas = rooms.areas;
            std::snprintf(text, sizeof(text), "%s", Describe(rooms).c_str());
        } else {
            std::snprintf(text, sizeof(text), "The 3D skybox's room was not looked for: %s", why);
        }
    } catch (...) {
        std::snprintf(text, sizeof(text), "The 3D skybox's room was not looked for: the map could not be read");
        areas.reset();
    }
    take(areas);
    L->PushBool(areas.any());
    L->PushString(text);
    return 2;
}

}  // namespace SkyboxRoom
