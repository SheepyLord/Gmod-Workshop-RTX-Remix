// The native loader's ADR 0457: regression for source/skybox_room_lua.h, RTX_FindSkyboxRoom. The function reads the map
// through a reader written in Lua and holds what it has read meanwhile. The stand-in Lua (fake_lua.h) raises its errors
// as LuaJIT does, past C++ frames without their destructors. Whatever the reader does at any of its calls, the function
// answers, hands over the rooms of the map it was given or none, and releases everything.
//   cl /EHsc /std:c++17 /W4 /WX /UNDEBUG /DGMOD_USE_SOURCESDK /I <garrysmod_common>/include /I tests/sdk
//      tests/skybox_room_lua_test.cpp
#include <cstddef>
#include <cstdlib>
#include <new>

namespace memory {
long long live = 0;
}
void* operator new(std::size_t size) {
    void* block = std::malloc(size ? size : 1);
    if (!block) throw std::bad_alloc();
    ++memory::live;
    return block;
}
void operator delete(void* block) noexcept {
    if (!block) return;
    --memory::live;
    std::free(block);
}
void operator delete(void* block, std::size_t) noexcept { operator delete(block); }

#define SKYBOX_ROOM_IN_LUA
#include "skybox_room_test.cpp"
#include "fake_lua.h"
#include "../source/map_reader_lua.cpp"
#include "../source/skybox_room_lua.h"

namespace {

fake::Lua* g_lua = nullptr;
std::vector<std::uint8_t> g_map, g_other;
int g_reads = 0, g_taken = 0;
SkyboxRoom::Areas g_areas;

enum class Do { Read, Raise, RaiseLater, Nil, Short, Long, Number, Table, Unload, Load, Again };
Do g_what = Do::Read;
int g_when = 0;

int find(lua_State* state) {
    return SkyboxRoom::FindFromLua(state->luabase, [](const SkyboxRoom::Areas& areas) {
        ++g_taken;
        g_areas = areas;
    });
}

int otherReader(lua_State*) {
    const auto offset = static_cast<std::size_t>(g_lua->GetNumber(1)), length = static_cast<std::size_t>(g_lua->GetNumber(2));
    g_lua->PushString(reinterpret_cast<const char*>(g_other.data() + offset), static_cast<unsigned int>(length));
    return 1;
}

int reader(lua_State*) {
    const auto offset = static_cast<std::size_t>(g_lua->GetNumber(1)), length = static_cast<std::size_t>(g_lua->GetNumber(2));
    const bool now = ++g_reads == g_when;
    const Do what = now ? g_what : Do::Read;
    switch (what) {
    case Do::Raise: g_lua->ThrowError("the reader's error");
    case Do::Nil: g_lua->PushNil(); return 1;
    case Do::Number: g_lua->PushNumber(5); return 1;
    case Do::Table: g_lua->CreateTable(); return 1;
    case Do::Unload:
    case Do::Load:
    case Do::Again: {
        // Lua that calls back into the module in the middle of the reading.
        auto& table = *g_lua->globals.table->at("RTXMapReader").table;
        std::vector<fake::Value> none, arguments;
        if (what != Do::Unload) arguments = {fake::num(static_cast<double>(g_other.size())), fake::func(otherReader)};
        g_lua->run(what == Do::Again ? find : table.at(what == Do::Load ? "Load" : "Unload").function, arguments, none);
        break;
    }
    default: break;
    }
    const std::size_t given = what == Do::Short ? length - 1 : what == Do::Long ? length + 1 : length;
    if (offset > g_map.size() || given > g_map.size() - offset) g_lua->PushNil();
    else g_lua->PushString(reinterpret_cast<const char*>(g_map.data() + offset), static_cast<unsigned int>(given));
    if (what == Do::RaiseLater) g_lua->ThrowError("raised with the bytes on the stack");
    return 1;
}

std::string ask(std::vector<fake::Value> arguments) {
    std::vector<fake::Value> results;
    if (!g_lua->run(find, std::move(arguments), results)) return "error: " + g_lua->error;
    std::string out;
    for (const auto& value : results) out += fake::print(value) + ';';
    return out;
}
std::string ask() { return ask({fake::num(static_cast<double>(g_map.size())), fake::func(reader)}); }

int run() {
    fake::Lua lua;
    g_lua = &lua;
    RTXMapReader::RegisterLua(&lua);
    Parts map;
    map.entities = kSpawn + camera("-1428 1645 5000");
    g_map = stacked(map);
    map.entities = kSpawn;
    g_other = stacked(map);
    lua.error.reserve(256);

    const std::string room = "true;\"3D skybox camera at -1428 1645 5000 (area 1): its room stays out of the whole-map drawing (rtx_patch_hide_skybox_room)\";";
    CHECK(ask() == room && g_areas[1] && g_areas.count() == 1 && g_taken == 1);
    const int reads = g_reads;
    CHECK(reads == 6);  // the header and five lumps

    struct Want {
        Do what;
        const char* answer;  // null: the room, as if the reader had only read
    };
    const std::string none = "false;\"The 3D skybox's room was not looked for: ";
    const std::string lost = "the map file is shorter than its header says\";";
    const Want wants[] = {{Do::Raise, "reading the map failed: the reader's error\";"},
                          {Do::RaiseLater, "reading the map failed: raised with the bytes on the stack\";"},
                          {Do::Nil, lost.c_str()}, {Do::Short, lost.c_str()}, {Do::Long, lost.c_str()},
                          {Do::Number, lost.c_str()}, {Do::Table, lost.c_str()},
                          {Do::Unload, nullptr}, {Do::Load, nullptr}, {Do::Again, nullptr}};
    int asked = 0;
    for (const auto& want : wants) {
        for (int when = 1; when <= reads; ++when) {
            g_what = want.what;
            g_when = when;
            const long long before = memory::live;
            {
                g_reads = g_taken = 0;
                g_areas.set();
                std::string got = ask();
                ++asked;
                const bool good = want.answer ? got == none + want.answer && g_areas.none() : got == room && g_areas[1] && g_areas.count() == 1;
                if (!good || g_taken != (want.what == Do::Again ? 2 : 1) || !lua.stack.empty()) {
                    std::printf("FAIL reader %d at read %d: %s\n", static_cast<int>(want.what), when, got.c_str());
                    ++failures;
                }
                g_what = Do::Read;
                std::vector<fake::Value> results;
                lua.run(lua.globals.table->at("RTXMapReader").table->at("Unload").function, {}, results);
            }
            if (memory::live != before) {
                std::printf("FAIL reader %d at read %d: %lld blocks were not released\n", static_cast<int>(want.what), when, memory::live - before);
                ++failures;
            }
        }
    }

    // Arguments: an error that names the argument, and nothing is handed over.
    g_taken = 0;
    CHECK(ask({}).compare(0, 7, "error: ") == 0);
    CHECK(ask({fake::num(2000)}).compare(0, 7, "error: ") == 0);
    CHECK(ask({fake::num(2000), fake::text("reader")}).compare(0, 7, "error: ") == 0);
    CHECK(g_taken == 0);
    for (const double size : {-1.0, 0.0, 12.0, 1e15, 2000.5}) {
        g_areas.set();
        CHECK(ask({fake::num(size), fake::func(reader)}) == none + "the map file's size is out of range\";" && g_areas.none());
    }
    // A map without a 3D skybox leaves nothing out.
    g_areas.set();
    CHECK(ask({fake::num(static_cast<double>(g_other.size())), fake::func(otherReader)}) == "false;\"The map has no 3D skybox.\";" && g_areas.none());
    if (failures) return 1;
    std::printf("PASS skybox room in Lua: %d answers with a reader that raises, returns something else or calls back\n", asked);
    return 0;
}

}  // namespace

int main() { return run(); }
