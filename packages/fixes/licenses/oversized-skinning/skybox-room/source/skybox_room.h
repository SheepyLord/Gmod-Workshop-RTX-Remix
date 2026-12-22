// GPL-2.0, like the rest of the RTX fixes. The native loader's ADR 0457: the room of a map's 3D skybox stays out of the
// whole-map drawing.
//
// A 3D skybox is a miniature that the mapper builds in a sealed room of the same map, often right above the part that is
// played: gm_construct's has a floor 30,000 units a side, 11,000 units over the plaza. The engine never draws that room
// from the map: it is an area of its own and no area portal leads there. The whole-map drawing (rtx_patch_forcenovis,
// rtx_patch_cullnode) asks neither the PVS nor the areas, so the path tracer had the room in its scene. It hung in the
// sky, and with the Sun more than about 38 degrees high no direct sunlight reached gm_construct's plaza.
//
// So the drawing asks about areas again, for that room alone: R_DrawLeaf adds a leaf's faces, its displacements and the
// leaf itself, whose static props and entities the client then draws, to the view's list, and it leaves the room's leafs
// out. A view from inside the room, the sky camera's own pass (r_3dsky 1) or a player who flies there, draws it as
// before. (R_CullNode, where the engine asks about areas, is not asked at all under the session's r_frustumcullworld 0.)
//
// No SDK and no Windows header: tests/skybox_room_test.cpp compiles this file with the map reader alone.
#pragma once

#include <bitset>
#include <cctype>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <string_view>
#include <vector>

#include "map_reader.h"

namespace SkyboxRoom {

// The engine's MAX_MAP_AREAS, and with it the 32 bytes of g_RenderAreaBits.
constexpr int kMaxAreas = 256;
constexpr int kSolid = 1;  // CONTENTS_SOLID
using Areas = std::bitset<kMaxAreas>;

enum class Verdict {
    Room,     // sealed, and nobody starts there: the 3D skybox's room
    Solid,    // the camera stands in solid or outside the map: no room to leave out
    Joined,   // an area portal leads out of the area: a part of the map that is played
    Players,  // players start there: the map is its own skybox
    Unknown,  // the map's areas do not say
};
struct Camera {
    rtxmap::Vec3 origin;
    int area = 0;
    Verdict verdict = Verdict::Unknown;
};
struct Rooms {
    Areas areas;  // left out of the whole-map drawing
    std::vector<Camera> cameras;
};

// The entity's place; false without one that can be read.
inline bool Origin(const rtxmap::Entity& entity, rtxmap::Vec3& out) {
    const std::string* text = entity.find("origin");
    if (!text) return false;
    const char* at = text->c_str();
    float values[3];
    for (float& value : values) {
        char* end = nullptr;
        value = std::strtof(at, &end);
        if (end == at || !std::isfinite(value)) return false;
        at = end;
    }
    out = {values[0], values[1], values[2]};
    return true;
}

// Where players start, in the classes GMod's base gamemode looks for (GM:PlayerSelectSpawn).
inline bool SpawnPoint(std::string_view name) {
    constexpr std::string_view kPrefix = "info_player_";
    if (name.substr(0, kPrefix.size()) == kPrefix) return true;
    for (const std::string_view other : {"gmod_player_start", "ins_spawnpoint", "aoc_spawnpoint", "dys_spawn_point",
                                         "diprip_start_team_blue", "diprip_start_team_red", "info_survivor_rescue"})
        if (name == other) return true;
    return false;
}

// The rooms of a map's sky cameras. Reads its entities, leafs, nodes, planes and areas (rtxmap::Parts::Places).
inline Rooms Find(const rtxmap::Map& map) {
    Rooms rooms;
    Areas players;
    // The area of a place, or 0 (what solid is in) for one in solid or outside the map.
    const auto area = [&map](const rtxmap::Vec3& place) {
        const int index = map.leafAt(place);
        if (index < 0 || std::size_t(index) >= map.leafs.size()) return 0;
        const auto& leaf = map.leafs[std::size_t(index)];
        return leaf.contents & kSolid ? 0 : leaf.area;
    };
    for (const auto& entity : map.entities) {
        const std::string* found = entity.find("classname");
        rtxmap::Vec3 place;
        if (!found || !Origin(entity, place)) continue;
        std::string name = *found;
        for (char& c : name) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        if (name == "sky_camera") rooms.cameras.push_back({place, area(place)});
        else if (SpawnPoint(name)) {
            const int at = area(place);
            if (at > 0 && at < kMaxAreas) players.set(std::size_t(at));
        }
    }
    for (Camera& camera : rooms.cameras) {
        const auto at = std::size_t(camera.area);
        if (camera.area <= 0) camera.verdict = Verdict::Solid;
        else if (camera.area >= kMaxAreas || at >= map.areaPortals.size() || map.areaPortals[at] < 0) camera.verdict = Verdict::Unknown;
        else if (map.areaPortals[at] > 0) camera.verdict = Verdict::Joined;
        else if (players[at]) camera.verdict = Verdict::Players;
        else {
            camera.verdict = Verdict::Room;
            rooms.areas.set(at);
        }
    }
    return rooms;
}

// A line for the console: each sky camera and what comes of it.
inline std::string Describe(const Rooms& rooms) {
    if (rooms.cameras.empty()) return "The map has no 3D skybox.";
    std::string text;
    for (const Camera& camera : rooms.cameras) {
        const char* what = "";
        switch (camera.verdict) {
        case Verdict::Room: what = "its room stays out of the whole-map drawing (rtx_patch_hide_skybox_room)"; break;
        case Verdict::Solid: what = "it stands in solid, so nothing is left out"; break;
        case Verdict::Joined: what = "its area opens into the rest of the map, so nothing is left out"; break;
        case Verdict::Players: what = "players start in its area, so nothing is left out"; break;
        case Verdict::Unknown: what = "the map does not say what its area joins, so nothing is left out"; break;
        }
        char line[192];
        std::snprintf(line, sizeof(line), "%s3D skybox camera at %.0f %.0f %.0f (area %d): %s", text.empty() ? "" : "; ",
                      camera.origin.x, camera.origin.y, camera.origin.z, camera.area, what);
        text += line;
        if (text.size() > 600) break;  // a map with many cameras
    }
    return text;
}

// Whether a leaf of `area` stays out of the view's list. `visible` is the engine's own g_RenderAreaBits: the areas that
// the view's area leads to, set anew for each view. Solid is in area 0.
inline bool LeftOut(int area, const Areas& rooms, const std::uint8_t* visible) {
    return area > 0 && area < kMaxAreas && rooms[std::size_t(area)] && !(visible[area >> 3] >> (area & 7) & 1);
}

// The engine's code, one signature for each engine line; tools/qa/hook_signature_audit.py reads them here.
//
// R_CullNode from its entry to where it looks an area up in g_RenderAreaBits. It also shows the area as the short 16
// bytes into a node, which a leaf shares (mnode_t and mleaf_t begin alike).
constexpr int kAreaOffset = 0x10;
inline constexpr char CullNodeAreasX[] =
    "48 83 EC 48 80 3D ? ? ? ? 00 48 8B D1 0F 29 74 24 30 0F 29 7C 24 20 44 0F 29 44 24 10 44 0F 29 0C 24 0F 85 ? ? ? ? "
    "48 0F BF 41 10 66 85 C0 0F 8E ? ? ? ? 4C 8B C0 4C 8D 0D ? ? ? ? 83 E0 07 49 8B C8 48 C1 F9 03 41 0F B6 84 81 ? ? ? ? "
    "42 84 84 09 ? ? ? ? 0F 84";
inline constexpr char CullNodeAreasClassic[] =
    "40 53 80 3D ? ? ? ? 00 4D 8B D8 48 8B DA 75 ? 4C 0F BF 52 10 66 45 85 D2 7E ? 41 8B CA 49 8B C2 83 E1 07 48 C1 F8 03 "
    "41 B8 01 00 00 00 41 D2 E0 48 8D 0D ? ? ? ? 44 84 04 08 75 04 B0 01 5B C3";
// Where the displacements of the table's address stand in it. Classic: one lea. x86-64: the image's base, then the
// table's place in the image.
struct Displacements {
    int lea;
    int table;  // 0: none
};
constexpr Displacements kAreaBitsX = {0x3D, 0x58}, kAreaBitsClassic = {0x35, 0};

// R_DrawLeaf(CWorldRenderList*, mleaf_t*) from its entry; both engine lines pass its arguments alike. It has one caller,
// R_RecursiveWorldNode.
inline constexpr char DrawLeafX[] =
    "40 56 41 55 41 57 48 83 EC 40 4C 8B FA 48 8B F1 E8 ? ? ? ? 8B 0D ? ? ? ? 49 BD 67 66 66 66 66 66 66 66 85 C9 78 ? "
    "48 8B 05 ? ? ? ? 4D 8B C7 4C 2B 40 18";
inline constexpr char DrawLeafClassic[] =
    "48 89 6C 24 18 48 89 7C 24 20 41 56 48 83 EC 30 48 8B EA 48 8B F9 E8 ? ? ? ? 8B 0D ? ? ? ? 49 BE 67 66 66 66 66 66 "
    "66 66 85 C9 78 ? 48 8B 05 ? ? ? ? 4C 8B C5 4C 2B 40 18";

// The address of g_RenderAreaBits, from an R_CullNode that matches.
inline const std::uint8_t* AreaBits(const std::uint8_t* entry, Displacements at) {
    std::int32_t displacement = 0, table = 0;
    std::memcpy(&displacement, entry + at.lea, 4);
    if (at.table) std::memcpy(&table, entry + at.table, 4);
    return entry + at.lea + 4 + std::ptrdiff_t(displacement) + table;
}

}  // namespace SkyboxRoom
