// The native loader's ADR 0457: regression for source/skybox_room.h. Which area of a map is the room of its 3D skybox,
// over small maps made in memory; which leafs a view leaves out; and the engine's code in the builds that were read.
//   cl /EHsc /std:c++17 /W4 /WX /UNDEBUG tests/skybox_room_test.cpp
//   skybox_room_test.exe                 the regression
//   skybox_room_test.exe <map.bsp> ...   what the package says about maps of the game
#define main map_reader_regression
#include "map_reader_test.cpp"
#undef main
#include "../source/skybox_room.h"
#include "../source/patch_group.h"

#include <fstream>
#include <initializer_list>

namespace {

using SkyboxRoom::Verdict;

// A map in four stacked parts: the played floor (z < 1000) on both sides of x = 0, solid from 1000 to 1100, and a room
// above it, as gm_construct's hangs over its plaza. Leaf 0 is the solid; 1 and 2 the floor's halves; 3 the room.
struct Parts {
    int areas[3] = {2, 2, 1};           // of the leafs 1 (x < 0), 2 (x >= 0) and 3 (the room)
    std::vector<int> portals{0, 0, 0};  // out of the areas 0, 1, 2
    std::string entities;
};
const std::string kSpawn = "{\n\"classname\" \"info_player_start\"\n\"origin\" \"100 0 50\"\n}\n";
std::string camera(const char* origin, const char* name = "sky_camera") {
    return std::string("{\n\"classname\" \"") + name + "\"\n\"origin\" \"" + origin + "\"\n\"scale\" \"16\"\n}\n";
}

std::vector<std::uint8_t> stacked(const Parts& parts) {
    Lumps l;
    Writer planes;
    for (const auto& p : {std::array<float, 4>{0, 0, 1, 1000}, {0, 0, 1, 1100}, {1, 0, 0, 0}}) {
        planes.vec(p[0], p[1], p[2]);
        planes.f32(p[3]);
        planes.i32(0);
    }
    l.data[1] = planes.bytes;
    Writer nodes;
    auto node = [&](int plane, int front, int back) {
        nodes.i32(plane);
        nodes.i32(front);
        nodes.i32(back);
        for (int i = 0; i < 10; ++i) nodes.u16(0);
    };
    node(0, 1, 2);
    node(1, -4, -1);
    node(2, -3, -2);
    l.data[5] = nodes.bytes;
    Writer leafs;
    auto leaf = [&](int contents, int cluster, int area) {
        leafs.i32(contents);
        leafs.u16(static_cast<std::uint16_t>(cluster));
        leafs.u16(static_cast<unsigned>(area) | (1u << 9));
        for (int i = 0; i < 12; ++i) leafs.u16(0);
    };
    leaf(1, -1, 0);
    for (int i = 0; i < 3; ++i) leaf(0, i, parts.areas[i]);
    l.data[10] = leafs.bytes;
    l.versions[10] = 1;
    Writer areas;
    int first = 0;
    for (const int portals : parts.portals) {
        areas.i32(portals);
        areas.i32(first);
        first += portals;
    }
    l.data[20] = areas.bytes;
    Writer entities;
    entities.text("{\n\"classname\" \"worldspawn\"\n}\n" + parts.entities);
    entities.u8(0);
    l.data[0] = entities.bytes;
    return assemble(l);
}

rtxmap::Map places(const std::vector<std::uint8_t>& bytes, const rtxmap::Inflate& inflate = {}) {
    const rtxmap::ReadAt readAt = [&](std::uint64_t offset, std::uint8_t* out, std::size_t length) {
        if (offset > bytes.size() || length > bytes.size() - offset) throw rtxmap::Error("short read");
        std::memcpy(out, bytes.data() + offset, length);
    };
    return rtxmap::Map::read(bytes.size(), readAt, inflate, rtxmap::Parts::Places);
}

// The rooms of a map with one camera, whose verdict must be `verdict`.
SkyboxRoom::Areas only(const Parts& parts, Verdict verdict, int line) {
    const auto rooms = SkyboxRoom::Find(places(stacked(parts)));
    if (rooms.cameras.size() != 1 || rooms.cameras[0].verdict != verdict || rooms.areas.any() != (verdict == Verdict::Room)) {
        std::printf("FAIL line %d: %s\n", line, SkyboxRoom::Describe(rooms).c_str());
        ++failures;
    }
    return rooms.areas;
}
#define ONLY(parts, verdict) only(parts, Verdict::verdict, __LINE__)

void testRooms() {
    Parts map;
    map.entities = kSpawn + camera("-1428 1645 5000");
    auto areas = ONLY(map, Room);  // as gm_construct: the room is area 1, the map area 2
    CHECK(areas.count() == 1 && areas[1]);
    const auto rooms = SkyboxRoom::Find(places(stacked(map)));
    CHECK(SkyboxRoom::Describe(rooms) == "3D skybox camera at -1428 1645 5000 (area 1): its room stays out of the whole-map drawing (rtx_patch_hide_skybox_room)");

    // A class name in capitals, as some compilers write it, and an origin with a sign and an exponent.
    map.entities = kSpawn + camera("+1.5e2 -0.5 5000.25", "SKY_CAMERA");
    ONLY(map, Room);
    // The camera above the same room, in the solid around it, and in the solid between.
    map.entities = kSpawn + camera("0 0 1050");
    ONLY(map, Solid);

    // The room and the played part are one area: a map without a wall between them.
    map.entities = kSpawn + camera("0 0 5000");
    map.areas[2] = 2;
    ONLY(map, Players);
    // The same without a spawn point there: nobody says that it is played, and the view's own area still draws it.
    map.areas[0] = 1;
    map.areas[2] = 1;
    map.entities = kSpawn + camera("0 0 5000");
    map.portals = {0, 1, 1};  // an area portal, a door or a window, joins 1 and 2
    ONLY(map, Joined);
    map.portals = {0, 0, 0};
    ONLY(map, Room);
    for (const char* name : {"info_player_deathmatch", "info_player_terrorist", "gmod_player_start", "INFO_PLAYER_TEAMSPAWN",
                             "info_survivor_rescue", "dys_spawn_point"}) {
        map.entities = camera("0 0 5000") + camera("-100 0 50", name);
        ONLY(map, Players);
    }
    // Other things in the room do not make it a played part, nor does a spawn point in solid.
    map.entities = kSpawn + camera("0 0 5000") + camera("10 0 5000", "light_environment") + camera("10 0 5000", "info_target") +
                   camera("0 0 1050", "info_player_start");
    ONLY(map, Room);

    // The map does not say what the area joins.
    map = Parts();
    map.entities = kSpawn + camera("0 0 5000");
    map.portals = {0};
    ONLY(map, Unknown);
    map.portals = {0, -1, 0};
    ONLY(map, Unknown);
    map.portals = std::vector<int>(300, 0);
    map.areas[2] = 260;  // the engine has room for 256 areas
    ONLY(map, Unknown);
    map.areas[2] = 255;
    areas = ONLY(map, Room);
    CHECK(areas[255]);

    // No 3D skybox, and cameras without a place.
    map = Parts();
    map.entities = kSpawn;
    CHECK(SkyboxRoom::Find(places(stacked(map))).cameras.empty());
    CHECK(SkyboxRoom::Describe({}) == "The map has no 3D skybox.");
    for (const char* origin : {"", "1 2", "a b c", "nan 0 5000", "1e99 0 0"}) {
        map.entities = kSpawn + camera(origin);
        CHECK(SkyboxRoom::Find(places(stacked(map))).cameras.empty());
    }
    map.entities = kSpawn + "{\n\"classname\" \"sky_camera\"\n}\n";
    CHECK(SkyboxRoom::Find(places(stacked(map))).cameras.empty());

    // Two cameras: each room for itself.
    map.areas[0] = 3;
    map.portals = {0, 0, 0, 0};
    map.entities = kSpawn + camera("0 0 5000") + camera("-50 0 0");
    auto both = SkyboxRoom::Find(places(stacked(map)));
    CHECK(both.cameras.size() == 2 && both.areas.count() == 2 && both.areas[1] && both.areas[3]);
    map.portals = {0, 0, 1, 1};
    both = SkyboxRoom::Find(places(stacked(map)));
    CHECK(both.areas.count() == 1 && both.areas[1] && both.cameras[1].verdict == Verdict::Joined);
    CHECK(SkyboxRoom::Describe(both).find("; 3D skybox camera at -50 0 0 (area 3): its area opens") != std::string::npos);
    // The console's line stays short whatever a map holds.
    map.entities.clear();
    for (int i = 0; i < 5000; ++i) map.entities += camera("0 0 5000");
    CHECK(SkyboxRoom::Describe(SkyboxRoom::Find(places(stacked(map)))).size() < 768);
}

void testReading() {
    Parts map;
    map.entities = kSpawn + camera("0 0 5000");
    // Only the lumps that say where a place is are read: rubbish in the others does not matter, and none is asked for.
    const auto bytes = stacked(map);
    auto rubbish = bytes;
    for (const unsigned lump : {2u, 3u, 4u, 6u, 7u, 14u, 26u, 35u, 44u}) {
        const std::uint32_t at = 8 + lump * 16, offset = static_cast<std::uint32_t>(rtxmap::kHeaderBytes);
        for (int i = 0; i < 4; ++i) {
            rubbish[at + i] = static_cast<std::uint8_t>(offset >> (8 * i));
            rubbish[at + 4 + i] = static_cast<std::uint8_t>(std::uint32_t(7) >> (8 * i));
        }
    }
    CHECK(SkyboxRoom::Find(places(rubbish)).areas[1]);
    bool threw = false;
    try {
        (void)readBytes(rubbish);
    } catch (const rtxmap::Error&) {
        threw = true;
    }
    CHECK(threw);
    // The whole reading is as it was, and has no areas.
    const auto whole = readBytes(sampleMap());
    CHECK(whole.areaPortals.empty() && whole.entities.size() == 3);

    // Damaged lumps are errors, never a wrong room.
    struct Damage {
        unsigned lump;
        int grow;
    };
    for (const auto& damage : {Damage{1, 1}, Damage{5, 4}, Damage{10, 2}, Damage{20, 4}}) {
        Lumps lumps;
        auto broken = bytes;
        const std::uint32_t at = 8 + damage.lump * 16 + 4;
        broken[at] = static_cast<std::uint8_t>(broken[at] - damage.grow);
        threw = false;
        try {
            (void)places(broken);
        } catch (const rtxmap::Error&) {
            threw = true;
        }
        CHECK(threw);
    }
    // A map with an area lump stored compressed.
    auto packed = bytes;
    const std::uint32_t entry = 8 + 20 * 16;
    std::uint32_t offset = 0;
    for (int i = 0; i < 4; ++i) offset |= std::uint32_t(packed[entry + i]) << (8 * i);
    const std::vector<std::uint8_t> areas(packed.begin() + offset, packed.begin() + offset + 24);
    Writer lzma;
    lzma.u32(0x414d5a4c);
    lzma.u32(24);
    lzma.u32(3);
    for (int i = 0; i < 5; ++i) lzma.u8(0);
    for (int i = 0; i < 3; ++i) lzma.u8(9);
    const auto moved = static_cast<std::uint32_t>(packed.size());
    packed.insert(packed.end(), lzma.bytes.begin(), lzma.bytes.end());
    for (int i = 0; i < 4; ++i) {
        packed[entry + i] = static_cast<std::uint8_t>(moved >> (8 * i));
        packed[entry + 4 + i] = static_cast<std::uint8_t>(static_cast<std::uint32_t>(lzma.bytes.size()) >> (8 * i));
        packed[entry + 12 + i] = static_cast<std::uint8_t>(std::uint32_t(24) >> (8 * i));
    }
    const auto inflate = [&](rtxmap::Bytes, std::uint8_t* out, std::size_t size) {
        if (size != areas.size()) return false;
        std::copy(areas.begin(), areas.end(), out);
        return true;
    };
    CHECK(SkyboxRoom::Find(places(packed, inflate)).areas[1]);
}

void testAnswers() {
    SkyboxRoom::Areas rooms;
    rooms.set(1);
    rooms.set(200);
    std::uint8_t visible[SkyboxRoom::kMaxAreas / 8] = {};
    visible[0] = 1 << 2;  // the view is in area 2, the map
    CHECK(SkyboxRoom::LeftOut(1, rooms, visible) && SkyboxRoom::LeftOut(200, rooms, visible));
    for (const int area : {2, 3, 199, 201, 255}) CHECK(!SkyboxRoom::LeftOut(area, rooms, visible));  // other parts, seen or not
    for (const int area : {-1, 0, 256, 511, -32768}) CHECK(!SkyboxRoom::LeftOut(area, rooms, visible));  // solid, and no area at all
    visible[0] = 0;  // the view is in solid or outside the map: the engine then sees every area, the room stays out
    CHECK(SkyboxRoom::LeftOut(1, rooms, visible));
    visible[0] = 1 << 1;  // the view is in the room: the sky camera's own pass, or a player who flew there
    CHECK(!SkyboxRoom::LeftOut(1, rooms, visible) && SkyboxRoom::LeftOut(200, rooms, visible));
    visible[25] = 1;
    CHECK(!SkyboxRoom::LeftOut(200, rooms, visible));
}

// The engine's code in the builds that were read: each signature fits its own line once and the other line never, and the
// address of g_RenderAreaBits comes out.
void testSites() {
    struct Build {
        const char* name;
        const char* cullNodeAreas;
        const char* drawLeaf;
        SkyboxRoom::Displacements at;
        std::uint32_t entry, bits;  // of R_CullNode and g_RenderAreaBits in engine.dll
        std::vector<std::uint8_t> cullNode, leaf;
    };
    const Build builds[] = {
        {"x86-64, 2026-12-02", SkyboxRoom::CullNodeAreasX, SkyboxRoom::DrawLeafX, SkyboxRoom::kAreaBitsX, 0x12c290, 0x7e8a50,
         {0x48, 0x83, 0xEC, 0x48, 0x80, 0x3D, 0xAD, 0xC7, 0x6B, 0x00, 0x00, 0x48, 0x8B, 0xD1, 0x0F, 0x29, 0x74, 0x24, 0x30,
          0x0F, 0x29, 0x7C, 0x24, 0x20, 0x44, 0x0F, 0x29, 0x44, 0x24, 0x10, 0x44, 0x0F, 0x29, 0x0C, 0x24, 0x0F, 0x85, 0xF6,
          0x00, 0x00, 0x00, 0x48, 0x0F, 0xBF, 0x41, 0x10, 0x66, 0x85, 0xC0, 0x0F, 0x8E, 0xE8, 0x00, 0x00, 0x00, 0x4C, 0x8B,
          0xC0, 0x4C, 0x8D, 0x0D, 0x2F, 0x3D, 0xED, 0xFF, 0x83, 0xE0, 0x07, 0x49, 0x8B, 0xC8, 0x48, 0xC1, 0xF9, 0x03, 0x41,
          0x0F, 0xB6, 0x84, 0x81, 0x30, 0x5E, 0x4D, 0x00, 0x42, 0x84, 0x84, 0x09, 0x50, 0x8A, 0x7E, 0x00, 0x0F, 0x84},
         {0x40, 0x56, 0x41, 0x55, 0x41, 0x57, 0x48, 0x83, 0xEC, 0x40, 0x4C, 0x8B, 0xFA, 0x48, 0x8B, 0xF1, 0xE8, 0xAB, 0xAE,
          0x00, 0x00, 0x8B, 0x0D, 0xF9, 0x2A, 0x6F, 0x00, 0x49, 0xBD, 0x67, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x85,
          0xC9, 0x78, 0x2A, 0x48, 0x8B, 0x05, 0x38, 0x23, 0x7C, 0x00, 0x4D, 0x8B, 0xC7, 0x4C, 0x2B, 0x40, 0x18}},
        {"public, build 27128702", SkyboxRoom::CullNodeAreasClassic, SkyboxRoom::DrawLeafClassic, SkyboxRoom::kAreaBitsClassic, 0x136ff0, 0x7e8190,
         {0x40, 0x53, 0x80, 0x3D, 0x6F, 0x1D, 0x6B, 0x00, 0x00, 0x4D, 0x8B, 0xD8, 0x48, 0x8B, 0xDA, 0x75, 0x56,
          0x4C, 0x0F, 0xBF, 0x52, 0x10, 0x66, 0x45, 0x85, 0xD2, 0x7E, 0x4B, 0x41, 0x8B, 0xCA, 0x49, 0x8B, 0xC2,
          0x83, 0xE1, 0x07, 0x48, 0xC1, 0xF8, 0x03, 0x41, 0xB8, 0x01, 0x00, 0x00, 0x00, 0x41, 0xD2, 0xE0, 0x48,
          0x8D, 0x0D, 0x67, 0x11, 0x6B, 0x00, 0x44, 0x84, 0x04, 0x08, 0x75, 0x04, 0xB0, 0x01, 0x5B, 0xC3},
         {0x48, 0x89, 0x6C, 0x24, 0x18, 0x48, 0x89, 0x7C, 0x24, 0x20, 0x41, 0x56, 0x48, 0x83, 0xEC, 0x30, 0x48,
          0x8B, 0xEA, 0x48, 0x8B, 0xF9, 0xE8, 0xB5, 0xA8, 0x00, 0x00, 0x8B, 0x0D, 0xE3, 0xAE, 0x6E, 0x00, 0x49,
          0xBE, 0x67, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x85, 0xC9, 0x78, 0x2A, 0x48, 0x8B, 0x05, 0xF2, 0x48, 0x7B,
          0x00, 0x4C, 0x8B, 0xC5, 0x4C, 0x2B, 0x40, 0x18}},
        {"dev, build 27327625", SkyboxRoom::CullNodeAreasClassic, SkyboxRoom::DrawLeafClassic, SkyboxRoom::kAreaBitsClassic, 0x136f70, 0x7dba10,
         {0x40, 0x53, 0x80, 0x3D, 0x6F, 0x56, 0x6A, 0x00, 0x00, 0x4D, 0x8B, 0xD8, 0x48, 0x8B, 0xDA, 0x75, 0x56,
          0x4C, 0x0F, 0xBF, 0x52, 0x10, 0x66, 0x45, 0x85, 0xD2, 0x7E, 0x4B, 0x41, 0x8B, 0xCA, 0x49, 0x8B, 0xC2,
          0x83, 0xE1, 0x07, 0x48, 0xC1, 0xF8, 0x03, 0x41, 0xB8, 0x01, 0x00, 0x00, 0x00, 0x41, 0xD2, 0xE0, 0x48,
          0x8D, 0x0D, 0x67, 0x4A, 0x6A, 0x00, 0x44, 0x84, 0x04, 0x08, 0x75, 0x04, 0xB0, 0x01, 0x5B, 0xC3},
         {0x48, 0x89, 0x6C, 0x24, 0x18, 0x48, 0x89, 0x7C, 0x24, 0x20, 0x41, 0x56, 0x48, 0x83, 0xEC, 0x30, 0x48,
          0x8B, 0xEA, 0x48, 0x8B, 0xF9, 0xE8, 0xA5, 0xA8, 0x00, 0x00, 0x8B, 0x0D, 0xC3, 0xE9, 0x6D, 0x00, 0x49,
          0xBE, 0x67, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x85, 0xC9, 0x78, 0x2A, 0x48, 0x8B, 0x05, 0xD2, 0x83, 0x7A,
          0x00, 0x4C, 0x8B, 0xC5, 0x4C, 0x2B, 0x40, 0x18}},
    };
    const auto matches = [](const char* text, const std::vector<std::uint8_t>& code) {
        std::vector<PatchGroup::SignatureByte> signature;
        CHECK(PatchGroup::ParseSignature(text, signature));
        int found = 0;
        PatchGroup::ScanRange(code.data(), code.size(), signature, [&](std::size_t) { ++found; });
        return found;
    };
    for (const auto& build : builds) {
        const bool x = build.at.table != 0;
        const auto bits = SkyboxRoom::AreaBits(build.cullNode.data(), build.at) - build.cullNode.data() + std::ptrdiff_t(build.entry);
        if (matches(build.cullNodeAreas, build.cullNode) != 1 || matches(build.drawLeaf, build.leaf) != 1 ||
            bits != std::ptrdiff_t(build.bits)) {
            std::printf("FAIL %s: area bits at %llx\n", build.name, static_cast<unsigned long long>(bits));
            ++failures;
        }
        CHECK(!matches(x ? SkyboxRoom::CullNodeAreasClassic : SkyboxRoom::CullNodeAreasX, build.cullNode));
        CHECK(!matches(x ? SkyboxRoom::DrawLeafClassic : SkyboxRoom::DrawLeafX, build.leaf));
    }
}

int describe(int count, char** paths) {
    for (int i = 0; i < count; ++i) {
        std::ifstream file(paths[i], std::ios::binary | std::ios::ate);
        if (!file) {
            std::printf("%s: cannot be opened\n", paths[i]);
            return 1;
        }
        const auto size = static_cast<std::uint64_t>(file.tellg());
        try {
            const auto map = rtxmap::Map::read(size, [&](std::uint64_t offset, std::uint8_t* out, std::size_t length) {
                file.seekg(static_cast<std::streamoff>(offset));
                if (!file.read(reinterpret_cast<char*>(out), static_cast<std::streamsize>(length))) throw rtxmap::Error("short read");
            }, {}, rtxmap::Parts::Places);
            const auto rooms = SkyboxRoom::Find(map);
            int leafs = 0;
            for (const auto& leaf : map.leafs) leafs += leaf.area > 0 && leaf.area < SkyboxRoom::kMaxAreas && rooms.areas[std::size_t(leaf.area)];
            std::printf("%s; %d of %zu leafs\n", SkyboxRoom::Describe(rooms).c_str(), leafs, map.leafs.size());
        } catch (const std::exception& error) {
            std::printf("%s\n", error.what());
            return 1;
        }
    }
    return 0;
}

int regression() {
    for (auto* test : {testRooms, testReading, testAnswers, testSites}) {
        try {
            test();
        } catch (const std::exception& e) {
            std::printf("FAIL: an unexpected error: %s\n", e.what());
            ++failures;
        }
    }
    if (failures) {
        std::printf("%d failure(s)\n", failures);
        return 1;
    }
    std::printf("PASS skybox room\n");
    return 0;
}

}  // namespace

#ifndef SKYBOX_ROOM_IN_LUA
int main(int argc, char** argv) { return argc > 1 ? describe(argc - 1, argv + 1) : regression(); }
#endif
