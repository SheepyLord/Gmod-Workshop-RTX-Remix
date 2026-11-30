#include "../source/bind_decision_cache.h"
#include <cassert>
#include <cstdio>
#include <new>
#include <string>
#include <thread>

using namespace BindDecisionCache;

struct Resource {
    int references = 0;
    int identity;
    char name[24];
    void IncrementReferenceCount() { ++references; }
    void DecrementReferenceCount() { assert(references > 0); --references; }
};

int main() {
    // A one-slot table forces eviction, including eviction by another thread.
    PinnedFacts<Resource, std::string, 1> table;
    decltype(table)::Reader first{}, second{};
    alignas(Resource) unsigned char storage[sizeof(Resource)];
    auto* live = new (storage) Resource{0, 1, "world/brick"};
    Resource other{0, 2, "vgui/icon"};
    bool hit;
    int builds = 0;
    auto read = [&](auto& reader, Resource* item, const char* group = nullptr) {
        return table.Read(reader, item, item->name, group, [&] {
            ++builds;
            return std::string(item->name);
        }, hit);
    };
    auto old = read(first, live);
    assert(!hit && builds == 1 && live->references == 1);
    assert(read(first, live) == old && hit && builds == 1);
    assert(read(second, live) == old && hit && live->references == 1);
    std::thread evict([&] { assert(*read(second, &other) == "vgui/icon" && !hit); });
    evict.join();
    assert(table.Evictions() == 1);
    assert(live->references == 0 && other.references == 1);
    live->~Resource();
    live = new (storage) Resource{0, 3, "engine/recycled"};
    // Same object address AND same name address, old facts deliberately still alive.
    auto replacement = read(first, live);
    assert(!hit && *replacement == "engine/recycled" && *old == "world/brick");
    assert(other.references == 0 && live->references == 1);
    int d3d = 0;
    Accepted<std::string> accepted{8, &d3d, 0, old, 12, 3};
    assert(accepted.Candidate(8, &d3d, 0, old.get()));
    assert(!accepted.Candidate(9, &d3d, 0, old.get())); // explicit invalidation before D3D reuse
    assert(!accepted.Candidate(8, &d3d, 1, old.get()));
    assert(!accepted.Candidate(8, &other, 0, old.get()));
    assert(!accepted.Candidate(8, &d3d, 0, replacement.get()));
    auto newGroup = read(first, live, "another group");
    assert(!hit && newGroup != replacement && live->references == 1);
    table.Clear();
    assert(live->references == 0 && other.references == 0);
    auto afterReload = read(first, live);
    assert(!hit && afterReload != replacement);
    table.Clear();
    live->~Resource();
    AcceptedTable<std::string, 4> variants;
    variants.Remember(accepted);
    variants.Remember({8, &d3d, 1, old, 16, 0});
    variants.Remember({8, &d3d, 0, replacement, 20, 2});
    for (int frame = 0; frame < 100; ++frame) {
        assert(variants.Find(8, &d3d, 0, old.get())->source == 12);
        assert(variants.Find(8, &d3d, 1, old.get())->source == 16);
        assert(variants.Find(8, &d3d, 0, replacement.get())->source == 20);
    }
    assert(!variants.Find(9, &d3d, 0, old.get()));
    variants.Remember({9, &d3d, 0, old, 21, 0});
    assert(variants.Find(9, &d3d, 0, old.get())->source == 21);

    struct Var {
        int symbol, texture;
        const char* name;
        int GetNameAsSymbol() const { return symbol; }
        const char* GetName() const { return name; }
    } firstVar{42, 0, "BASE"}, reloaded{42, 3, "base"}, dummy{7, 1, "dummy"};
    struct Material {
        Var* live;
        Var* exact;
        int lookups = 0;
        bool ready = true;
        bool IsPrecached() const { return ready; }
        Var* FindVarFast(const char*, unsigned*) const { return live; }
        Var* FindVar(const char*, bool* found, bool) {
            ++lookups;
            *found = exact != nullptr;
            return exact;
        }
    } material{&firstVar, &firstVar};
    SamplerLookup lookup;
    assert(lookup.Find(&material, "base")->texture == 0);
    firstVar.texture = 9; // a proxy/Lua edit, same material, same variable
    assert(lookup.Find(&material, "base")->texture == 9 && material.lookups == 1);
    material.live = material.exact = &reloaded;
    assert(lookup.Find(&material, "base") == &reloaded && material.lookups == 1);
    material.live = &dummy;
    material.exact = nullptr;
    assert(!lookup.Find(&material, "base") && !lookup.Find(&material, "base") && material.lookups == 2);
    material.live = nullptr;
    assert(!lookup.Find(&material, "base"));
    // A cold shader has no fast slot yet. FindVar can prepare it on this call.
    material.ready = false;
    material.exact = &reloaded;
    assert(lookup.Find(&material, "base") == &reloaded && material.lookups == 3);
    // A named but currently missing variable cannot poison the next lookup.
    SamplerLookup ambiguous;
    material.ready = true;
    material.live = &reloaded;
    material.exact = nullptr;
    assert(!ambiguous.Find(&material, "base"));
    material.exact = &reloaded;
    assert(ambiguous.Find(&material, "base") == &reloaded);
    assert(DimensionsMatch(32, 16, 32, 16) && DimensionsMatch(32, 16, 0, -1));
    assert(!DimensionsMatch(32, 16, 64, 16) && !DimensionsMatch(32, 16, 32, 8));
    for (unsigned stage = 0; stage <= 4; ++stage) {
        for (int detail = 0; detail < 4; ++detail) {
            for (bool same : {false, true}) {
                const bool expected = (stage == 1 && detail == 1) ||
                    (stage == 1 && detail == 3 && same) || (stage == 2 && detail == 2);
                assert(LiveDetail(stage, detail, same) == expected);
            }
        }
    }
    std::puts("PASS bind decision cache");
}
