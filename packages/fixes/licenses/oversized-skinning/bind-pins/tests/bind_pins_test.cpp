#include "../source/bind_decision_cache.h"

#include <cassert>
#include <cstdio>
#include <new>
#include <string>

#ifdef NDEBUG
#error The bind pins regression requires assertions.
#endif

using namespace BindDecisionCache;

// A resource whose owner can delete it at any time: the table must never take or drop a reference.
struct Resource {
    int references = 0;
    char name[24];
    void IncrementReferenceCount() { ++references; }
    void DecrementReferenceCount() { --references; }
};

int main() {
    // The native loader's code validation of 2026-12-01 (F1): which materials the bind cache may pin.
    static_assert(PinnedMaterial(false, false), "a scene material is pinned");
    static_assert(!PinnedMaterial(true, false), "never the VGUI texture group's");
    static_assert(!PinnedMaterial(false, true), "never a non-scene name's");
    static_assert(!PinnedMaterial(true, true), "neither");

    TextFacts<Resource, std::string, 4> table;
    int builds = 0;
    bool hit = false;
    auto read = [&](Resource* item, const char* name, bool flag) {
        return table.Read(item, name, flag, [&] {
            ++builds;
            return std::string(name ? name : "<null>") + (flag ? "+" : "");
        }, hit);
    };

    alignas(Resource) unsigned char storage[sizeof(Resource)];
    auto* live = new (storage) Resource{0, "__vgui_texture_7"};
    const auto first = read(live, live->name, false);
    assert(!hit && builds == 1 && *first == "__vgui_texture_7");
    assert(read(live, live->name, false) == first && hit && builds == 1);
    assert(live->references == 0);

    // The owner deletes it; a new material at the same address, its name in the same buffer, other text: read again.
    live->~Resource();
    live = new (storage) Resource{0, "__vgui_texture_8"};
    const auto second = read(live, live->name, false);
    assert(!hit && builds == 2 && *second == "__vgui_texture_8");
    assert(*first == "__vgui_texture_7");  // an earlier reader's copy stays as it was
    assert(read(live, live->name, false) == second && hit && builds == 2);

    // The flag (the VGUI group's answer) is part of the key.
    assert(*read(live, live->name, true) == "__vgui_texture_8+" && !hit && builds == 3);
    assert(*read(live, live->name, false) == "__vgui_texture_8" && !hit && builds == 4);

    // A null name reads as empty text, and an empty name is the same text.
    assert(*read(live, nullptr, false) == "<null>" && !hit && builds == 5);
    assert(read(live, "", false) && hit && builds == 5);

    // Many objects share four slots: each replaces what was there, and nothing is ever retained.
    Resource others[64];
    for (int i = 0; i < 64; ++i) {
        std::snprintf(others[i].name, sizeof(others[i].name), "vgui/icon%d", i);
        assert(*read(&others[i], others[i].name, false) == others[i].name);
    }
    for (const auto& other : others) assert(other.references == 0);
    assert(live->references == 0);

    // Clear forgets every slot.
    read(live, live->name, false);
    table.Clear();
    const int before = builds;
    read(live, live->name, false);
    assert(!hit && builds == before + 1);
    live->~Resource();

    std::puts("PASS bind pins: menu and web panels' materials are never retained; facts by object, exact text and flag");
    return 0;
}
