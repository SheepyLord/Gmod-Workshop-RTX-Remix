// The native loader's security review of 2026-12-21 (ADR 0454): regression for source/map_reader_lua.cpp, the global
// table RTXMapReader. Lua may run in any call that allocates while an answer is built. Here it does, at each of those
// calls in turn: it unloads the map, loads another one, asks for another answer or raises an error. An answer is always
// the whole answer of the map it began with, or an error; and every map is released, an error or not.
//   cl /EHsc /std:c++17 /W4 /WX /UNDEBUG /DGMOD_USE_SOURCESDK /I <garrysmod_common>/include /I tests/sdk
//      tests/map_reader_lua_test.cpp
#include <cstddef>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <new>

// Every block of memory is counted. A map's blocks are overwritten when they are released and stay out of use until the
// answer is checked, so that reading one after its release shows.
namespace memory {
struct alignas(16) Header {
    std::size_t size;
    bool map;
};
long long live = 0;
bool loadingMap = false;
constexpr int kKept = 1 << 14;
Header* released[kKept];
int releasedCount = 0;
void forget() {
    while (releasedCount) std::free(released[--releasedCount]);
}
}  // namespace memory
void* operator new(std::size_t size) {
    auto* header = static_cast<memory::Header*>(std::malloc(sizeof(memory::Header) + size));
    if (!header) throw std::bad_alloc();
    header->size = size;
    header->map = memory::loadingMap;
    ++memory::live;
    return header + 1;
}
void operator delete(void* block) noexcept {
    if (!block) return;
    auto* header = static_cast<memory::Header*>(block) - 1;
    --memory::live;
    std::memset(block, 0xDD, header->size);
    if (header->map && memory::releasedCount < memory::kKept) memory::released[memory::releasedCount++] = header;
    else std::free(header);
}
void operator delete(void* block, std::size_t) noexcept { operator delete(block); }

// The reader itself and the map its regression makes.
#define main map_reader_regression
#include "map_reader_test.cpp"
#undef main
#include "fake_lua.h"
#include "../source/map_reader_lua.cpp"

namespace {

using fake::Value;

fake::Lua* g_lua = nullptr;
const std::vector<std::uint8_t>* g_file = nullptr;  // what reader() reads
void (*g_onRead)() = nullptr;                       // called in each reader() call

int reader(lua_State*) {
    if (g_onRead) g_onRead();
    const auto offset = static_cast<std::size_t>(g_lua->GetNumber(1));
    const auto length = static_cast<std::size_t>(g_lua->GetNumber(2));
    if (offset > g_file->size() || length > g_file->size() - offset) g_lua->PushNil();
    else g_lua->PushString(reinterpret_cast<const char*>(g_file->data() + offset), static_cast<unsigned int>(length));
    return 1;
}

// Another map: nearly every answer about it differs from sampleMap()'s, and it has no displacement.
std::vector<std::uint8_t> otherMap() {
    auto l = sampleLumps();
    const std::string entities = "{\n\"classname\" \"worldspawn\"\n\"skyname\" \"sky_night_01\"\n}\n";
    l.data[0].assign(entities.begin(), entities.end());
    l.data[0].push_back(0);
    std::memcpy(l.data[43].data(), "OTHER", 5);
    for (unsigned lump : {26u, 33u, 48u}) l.data.erase(lump);
    std::memset(l.data[7].data() + 12, 0xff, 2);         // the face's displacement: none
    l.data[3][2] ^= 0x40;                                // a vertex moved
    l.data[14][2] ^= 0x40;                               // the world's box
    for (unsigned lump : {15u, 54u}) l.data[lump].resize(88);  // one light
    l.data[10][32 + 4] = 1;                              // leaf 1's cluster
    l.data[10][32 + 22] = 0;                             // leaf 1's faces: none
    l.data[6][72 + 2] ^= 0x40;                           // a texture vector
    l.data[4][20] = 1;                                   // what cluster 0 sees
    std::memcpy(l.data[35].data() + 24 + 128, "other", 5);  // the second prop model's name
    auto bytes = assemble(l);
    bytes[rtxmap::kHeaderBytes - 4] = 78;                // the map's revision
    const auto at = 8 + 35 * 16;
    std::uint32_t game = 0;
    std::memcpy(&game, bytes.data() + at, 4);
    const std::uint32_t payload = game + 4 + 16;
    std::memcpy(bytes.data() + game + 4 + 8, &payload, 4);
    return bytes;
}

fake::CFunc function(const char* name) {
    return g_lua->globals.table->at("RTXMapReader").table->at(name).function;
}

// A call as Lua makes it: the printed results, or "error: " and its text.
std::string call(const char* name, const std::vector<Value>& arguments) {
    std::vector<Value> results;
    if (!g_lua->run(function(name), arguments, results)) return "error: " + g_lua->error;
    std::string out;
    for (const auto& v : results) out += fake::print(v) + ';';
    return out;
}

std::string load(const std::vector<std::uint8_t>& file) {
    const auto* before = g_file;
    const bool nested = memory::loadingMap;
    g_file = &file;
    memory::loadingMap = true;
    std::vector<Value> results;
    const bool good = g_lua->run(function("Load"), {fake::num(static_cast<double>(file.size())), fake::func(reader)}, results);
    memory::loadingMap = nested;
    g_file = before;
    if (!good) return "error: " + g_lua->error;
    return fake::print(results.at(0)) + (results.size() > 1 ? ' ' + results[1].string : "");
}

struct Case {
    const char* name;
    std::vector<Value> arguments;
};
std::vector<Case> cases() {
    using fake::flag;
    using fake::num;
    const Value low = fake::vec(-100, -100, -10), high = fake::vec(100, 100, 200), above = fake::vec(3, 5, 60);
    return {
        {"Header", {}},
        {"Entities", {}},
        {"Textures", {}},
        {"Faces", {}},
        {"Face", {num(0)}},
        {"Face", {num(99)}},
        {"FaceVertices", {num(0)}},
        {"FaceVertices", {num(99)}},
        {"TexInfo", {num(1)}},
        {"TexInfo", {num(0.5)}},
        {"Leafs", {}},
        {"LeafFaces", {num(1)}},
        {"LeafFaces", {num(3)}},
        {"Models", {}},
        {"StaticProps", {}},
        {"StaticPropModels", {}},
        {"WorldLights", {}},
        {"WorldLights", {flag(true)}},
        {"DispInfos", {}},
        {"DispVerts", {}},
        {"Displacement", {num(0)}},
        {"Displacement", {num(1)}},
        {"LeafAt", {above}},
        {"LeafAt", {above, num(1)}},
        {"ContentsAt", {above}},
        {"LeafsInBox", {low, high}},
        {"LeafsInBox", {low, high, num(9)}},
        {"VisibleClusters", {num(0)}},
        {"VisibleClusters", {num(0), flag(true)}},
        {"VisibleClusters", {num(1e12)}},
        {"Clusters", {}},
        {"TraceFaces", {fake::vec(3, 5, 200), fake::vec(3, 5, -200)}},
        {"TraceFaces", {fake::vec(3, 5, 200), fake::vec(3, 5, 300)}},
        {"LeafDisplacements", {}},
        {"BoxOutside", {low, high}},
        {"WorldFaceBounds", {}},
        {"WorldFaceBounds", {low, high}},
        {"ModelBoxes", {fake::text("too short")}},
    };
}

enum class Act { Unload, LoadOther, Again, Body, Error };
const char* const kActs[] = {"Unload", "LoadOther", "Again", "Body", "Error"};
const std::string kNoMap = "error: RTXMapReader: no map is loaded";

struct Plan {
    int step = 0;
    Act act = Act::Unload;
    const Case* asked = nullptr;
    const std::vector<std::uint8_t>* other = nullptr;
    std::string inner;
} g_plan;

// What Lua does at the planned call. The collector does not run inside a finalizer.
void act() {
    switch (g_plan.act) {
    case Act::Unload: g_plan.inner = call("Unload", {}); break;
    case Act::LoadOther: g_plan.inner = load(*g_plan.other); break;
    case Act::Again: g_plan.inner = call(g_plan.asked->name, g_plan.asked->arguments); break;
    case Act::Body: {
        // The function that builds an answer, called by Lua itself.
        std::vector<Value> none;
        g_plan.inner = g_lua->run(RTXMapReader::runBody, {}, none) ? "built" : "error: " + g_lua->error;
        break;
    }
    case Act::Error: break;
    }
}
void collect(fake::Lua& lua) {
    if (lua.steps != g_plan.step) return;
    lua.collector = nullptr;
    act();
    lua.collector = collect;
    if (g_plan.act == Act::Error) lua.ThrowError("a finalizer's error");
}

// call(), and whether it read memory that was gone.
int readsGoneMemory(unsigned long code) {
    return code == EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH;
}
void callInto(std::string* out, const Case* c) { *out = call(c->name, c->arguments); }
bool survives(std::string* out, const Case* c) {
    __try {
        callInto(out, c);
        return true;
    } __except (readsGoneMemory(GetExceptionCode())) {
        return false;
    }
}

int answers = 0;
int wrong = 0;
void expect(bool good, const Case& c, const char* what, const std::string& got) {
    if (good) return;
    ++failures;
    if (++wrong <= 40)
        std::printf("FAIL %s, %s at call %d: %s: %.120s\n", c.name, kActs[static_cast<int>(g_plan.act)], g_plan.step, what,
                    got.c_str());
}

void everyAnswerAtEveryCall(const std::vector<std::uint8_t>& map, const std::vector<std::uint8_t>& other) {
    const auto all = cases();
    std::vector<std::string> ofMap, ofOther;
    std::vector<int> steps;
    CHECK(load(other) == "true");
    for (const auto& c : all) ofOther.push_back(call(c.name, c.arguments));
    CHECK(load(map) == "true");
    int different = 0;
    for (const auto& c : all) {
        g_lua->steps = 0;
        ofMap.push_back(call(c.name, c.arguments));
        steps.push_back(g_lua->steps);
        different += ofMap.back() != ofOther[ofMap.size() - 1];
    }
    CHECK(different > 20);  // so an answer from the wrong map shows
    call("Unload", {});
    memory::forget();
    g_plan.other = &other;
    for (std::size_t i = 0; i < all.size(); ++i) {
        const auto& c = all[i];
        g_plan.asked = &c;
        for (int act = 0; act < 5; ++act) {
            for (int step = 1; step <= steps[i]; ++step) {
                g_plan.act = static_cast<Act>(act);
                g_plan.step = step;
                g_plan.inner.clear();
                const auto empty = memory::live;
                {
                    CHECK(load(map) == "true");
                    std::string got, inner;
                    got.reserve(1 << 14);
                    g_lua->error.reserve(256);
                    const auto before = memory::live;
                    g_lua->steps = 0;
                    g_lua->collector = collect;
                    const bool survived = survives(&got, &c);
                    g_lua->collector = nullptr;
                    ++answers;
                    inner = std::move(g_plan.inner);
                    g_plan.inner = std::string();
                    if (!survived) {
                        expect(false, c, "it read memory that was released", "");
                        g_lua->stack.clear();
                        call("Unload", {});
                        memory::forget();
                        continue;
                    }
                    switch (g_plan.act) {
                    case Act::Unload:
                        // Before the answer began, the map was gone; after that, the answer is complete.
                        expect(got == ofMap[i] || (step == 1 && got == kNoMap), c, "the answer changed", got);
                        expect(call("IsLoaded", {}) == "false;", c, "the map stayed", "");
                        break;
                    case Act::LoadOther:
                        expect(inner == "true", c, "the other map did not load", inner);
                        expect(got == ofMap[i] || (step == 1 && got == ofOther[i]), c, "the answer changed", got);
                        expect(call(c.name, c.arguments) == ofOther[i], c, "the other map is not the loaded one", "");
                        break;
                    case Act::Again:
                        expect(inner == ofMap[i], c, "the answer inside changed", inner);
                        expect(got == ofMap[i], c, "the answer changed", got);
                        break;
                    case Act::Body:
                        expect(inner.compare(0, 6, "error:") == 0, c, "the builder ran without an answer to build", inner);
                        expect(got == ofMap[i], c, "the answer changed", got);
                        break;
                    case Act::Error:
                        expect(got == "error: a finalizer's error", c, "the error was lost", got);
                        expect(call(c.name, c.arguments) == ofMap[i], c, "the next answer changed", "");
                        break;
                    }
                    if (g_plan.act == Act::Error || g_plan.act == Act::Body)
                        expect(memory::live <= before + 2, c, "memory was not released",
                               std::to_string(memory::live - before) + " blocks");
                    call("Unload", {});
                }
                expect(memory::live == empty, c, "the map was not released", std::to_string(memory::live - empty) + " blocks");
                memory::forget();
            }
        }
    }
}

int g_reads = 0;
void onRead() {
    if (++g_reads != g_plan.step) return;
    auto* const again = g_onRead;
    g_onRead = nullptr;
    act();
    g_onRead = again;
    if (g_plan.act == Act::Error) g_lua->ThrowError("the reader's error");
}

// The reader is Lua too: whatever it does to the loaded map, the map being read becomes the loaded one, or, after the
// reader's own error, none is.
void everyReadOfALoad(const std::vector<std::uint8_t>& map, const std::vector<std::uint8_t>& other) {
    const Case entities{"Entities", {}};
    CHECK(load(map) == "true");
    const std::string ofMap = call("Entities", {});
    g_reads = 0;
    g_plan = {};
    g_onRead = onRead;
    CHECK(load(map) == "true");
    const int reads = g_reads;
    g_onRead = nullptr;
    CHECK(reads > 5);
    call("Unload", {});
    memory::forget();
    g_plan.other = &other;
    for (const Act action : {Act::Unload, Act::LoadOther, Act::Error}) {
        for (int read = 1; read <= reads; ++read) {
            g_plan.act = action;
            g_plan.step = read;
            g_reads = 0;
            const auto empty = memory::live;
            {
                CHECK(load(other) == "true");
                g_onRead = onRead;
                const std::string got = load(map);
                g_onRead = nullptr;
                ++answers;
                g_plan.inner = std::string();
                if (action == Act::Error) {
                    expect(got == "false reading the map failed: the reader's error", entities, "Load's answer changed", got);
                    expect(call("IsLoaded", {}) == "false;", entities, "a map stayed", "");
                } else {
                    expect(got == "true" && call("Entities", {}) == ofMap, entities, "Load took another map", got);
                }
                call("Unload", {});
            }
            expect(memory::live == empty, entities, "Load kept memory", std::to_string(memory::live - empty) + " blocks");
            memory::forget();
        }
    }
}

void theRest(const std::vector<std::uint8_t>& map) {
    CHECK(call("Entities", {}) == kNoMap);
    CHECK(call("Clusters", {}) == kNoMap);
    CHECK(call("LeafAt", {fake::vec(0, 0, 0)}) == kNoMap);
    CHECK(call("IsLoaded", {}) == "false;");
    CHECK(load(map) == "true");
    CHECK(call("IsLoaded", {}) == "true;");
    // An argument's error names the argument, whether the function or the map refuses it.
    CHECK(call("FaceVertices", {fake::num(1)}) == "error: bad argument #1 (index out of range)");
    CHECK(call("FaceVertices", {fake::num(-1)}) == "error: bad argument #1 (index out of range)");
    CHECK(call("LeafFaces", {fake::num(3)}) == "error: bad argument #1 (index out of range)");
    CHECK(call("LeafsInBox", {fake::vec(0, 0, 0), fake::vec(1, 1, 1), fake::num(9)}) ==
          "error: bad argument #3 (index out of range)");
    CHECK(call("LeafAt", {fake::vec(0, 0, 0), fake::num(9)}) == "error: bad argument #2 (index out of range)");
    CHECK(call("LeafAt", {fake::vec(std::numeric_limits<float>::infinity(), 0, 0)}) == "error: bad argument #1 (the vector is not finite)");
    // A load that fails leaves no map: the previous one went first.
    auto truncated = map;
    truncated.resize(rtxmap::kHeaderBytes + 8);
    CHECK(load(truncated).compare(0, 6, "false ") == 0);
    CHECK(call("IsLoaded", {}) == "false;");
    CHECK(load(map) == "true");
    CHECK(load(std::vector<std::uint8_t>(16)) == "false the map file's size is out of range");
    CHECK(call("IsLoaded", {}) == "false;");
    memory::forget();
}

// ADR 0512: a map whose compiler left edges without a vertex behind loads and answers as without them. A face of such an
// edge, as only a crafted map has it, is one without corners in every answer; the map stays loaded.
void edgesWithoutVertexes(const std::vector<std::uint8_t>& map) {
    const std::vector<Value> face{fake::num(0)}, down{fake::vec(3, 5, 200), fake::vec(3, 5, -200)};
    CHECK(load(map) == "true");
    const std::string corners = call("FaceVertices", face), surface = call("Displacement", face), hit = call("TraceFaces", down);
    CHECK(load(finished(withLeftovers(65535, 65535))) == "true");
    CHECK(call("FaceVertices", face) == corners && call("Displacement", face) == surface && call("TraceFaces", down) == hit);
    for (const bool displaced : {true, false}) {
        auto lumps = sampleLumps();
        if (!displaced) setU16(lumps.data[7], 12, 65535);
        CHECK(load(finished(lumps)) == "true");
        CHECK(call("TraceFaces", down) != "nil;");
        setU16(lumps.data[12], 4, 65535);  // the first vertex of the face's second edge
        CHECK(load(finished(lumps)) == "true");
        CHECK(call("IsLoaded", {}) == "true;");
        CHECK(call("FaceVertices", face) == "{};");
        CHECK(call("Displacement", face) == "nil;\"a displacement's face is not a quad\";");
        CHECK(call("TraceFaces", down) == "nil;");
        CHECK(call("LeafDisplacements", {}) == "{};");
        CHECK(call("WorldFaceBounds", {}) == "nil;");
        CHECK(call("Face", face).find("numedges=4") != std::string::npos);
    }
    call("Unload", {});
    memory::forget();
}

}  // namespace

int main() {
    if (map_reader_regression() != 0) return 1;
    fake::Lua lua;
    g_lua = &lua;
    RTXMapReader::RegisterLua(&lua);
    CHECK(lua.stack.empty());
    const auto map = sampleMap(), other = otherMap();
    theRest(map);
    edgesWithoutVertexes(map);
    everyAnswerAtEveryCall(map, other);
    everyReadOfALoad(map, other);
    if (failures) {
        std::printf("FAIL map reader in Lua: %d checks\n", failures);
        return 1;
    }
    std::printf("PASS map reader in Lua: %d answers with Lua running inside, each whole or an error, every map released\n",
                answers);
    return 0;
}
