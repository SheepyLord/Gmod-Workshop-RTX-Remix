#include "../source/bind_decision_cache.h"
#include <cassert>
#include <cstdio>
#include <memory>
#include <new>
#include <set>
#include <string>
#include <thread>
#include <vector>

using namespace BindDecisionCache;

struct Resource {
    int references = 0;
    int identity;
    char name[24];
    void IncrementReferenceCount() { ++references; }
    void DecrementReferenceCount() { assert(references > 0); --references; }
};

// The twenty-ninth patch (draw-cost): a retained object is known by its address alone, for exactly as long as it is held.
static void Recalled() {
    PinnedFacts<Resource, std::string, 2> table;
    decltype(table)::Reader first{}, second{};
    bool hit;
    int builds = 0;
    const auto read = [&](auto& reader, Resource* item, const char* group = nullptr) {
        return table.Read(reader, item, item->name, group, [&] { ++builds; return std::string(item->name); }, hit);
    };
    alignas(Resource) unsigned char storage[sizeof(Resource)];
    auto* live = new (storage) Resource{0, 1, "world/brick"};
    Resource other{0, 2, "world/floor"}, third{0, 3, "world/roof"};
    assert(!table.Recall(first, live));                       // never read
    const auto facts = read(first, live);
    assert(table.Recall(first, live) == facts.get());         // the very facts, no name asked for
    assert(!table.Recall(second, live));                      // another thread reads for itself
    assert(read(second, live) == facts && table.Recall(second, live) == facts.get() && builds == 1);
    read(first, &other);
    assert(table.Recall(first, live) == facts.get() && table.Recall(first, &other)->compare("world/floor") == 0);

    // A third object takes the first one's slot, on another thread: only the one that was let go is forgotten.
    std::thread evict([&] { read(second, &third); });
    evict.join();
    assert(table.Evictions() == 1 && live->references == 0);
    assert(!table.Recall(first, live) && !table.Recall(second, live));
    assert(*table.Recall(first, &other) == "world/floor");    // still held: answered after another release too
    assert(*table.Recall(first, &other) == "world/floor");
    assert(!table.Recall(first, &third) && *table.Recall(second, &third) == "world/roof");

    // The engine deletes it and makes another at the same address, its name in the same buffer.
    live->~Resource();
    live = new (storage) Resource{0, 4, "world/other"};
    assert(!table.Recall(first, live) && !table.Recall(second, live));
    assert(*read(first, live) == "world/other" && !hit && *table.Recall(first, live) == "world/other");

    // Facts built again for a held object replace what was recalled.
    const auto grouped = read(first, live, "a group");
    assert(!hit && table.Recall(first, live) == grouped.get());

    // Clear lets everything go, for every thread.
    table.Clear();
    assert(live->references == 0 && other.references == 0 && third.references == 0);
    assert(!table.Recall(first, live) && !table.Recall(first, &other) && !table.Recall(second, &third));
    live->~Resource();

    // Many more objects than places and slots: an answer is right or there is none, and a table that forgets its oldest
    // copies hands out no dead facts.
    PinnedFacts<Resource, std::string, 256> wide;
    decltype(wide)::Reader reader{};
    std::vector<std::unique_ptr<Resource>> many;
    for (int i = 0; i < 3000; ++i) {
        many.push_back(std::make_unique<Resource>());
        std::snprintf(many.back()->name, sizeof(many.back()->name), "models/m%d", i);
    }
    std::size_t answered = 0;
    for (int round = 0; round < 3; ++round) {
        for (int i = 0; i < 3000; ++i) {
            auto* item = many[static_cast<std::size_t>(i)].get();
            wide.Read(reader, item, item->name, nullptr, [&] { return std::string(item->name); }, hit);
            for (int back = 0; back < 300 && back <= i; back += 7) {
                auto* earlier = many[static_cast<std::size_t>(i - back)].get();
                const auto* known = wide.Recall(reader, earlier);
                assert(!known || *known == earlier->name);
                assert(!known || earlier->references == 1);  // let go: not known
                answered += known != nullptr;
            }
        }
    }
    assert(answered > 150000);
    wide.Clear();
    for (const auto& item : many) assert(item->references == 0);

    // The engine's pools put objects at one distance. A thousand of them use the places well.
    for (const std::uintptr_t distance : {0xE0u, 0x88u, 0x90u, 0xC0u, 0x120u}) {
        std::set<std::size_t> places;
        for (std::uintptr_t i = 0; i < 1024; ++i) places.insert(SlotFor<2048>(reinterpret_cast<const void*>(0x1f2e4a60000ull + i * distance)));
        assert(places.size() > 800);
    }
}

// One thread recalls while another lets objects go and has them made again at the same addresses. As in the game, an
// object is not deleted while the first thread draws with it, nor while it is held.
static void RecalledBesideReleases() {
    struct Shared {
        std::atomic<int> references{0};
        std::atomic<int> identity{0};
        std::atomic<bool> drawing{false};
        void IncrementReferenceCount() { ++references; }
        void DecrementReferenceCount() { --references; }
    };
    static Shared objects[48];
    using Table = PinnedFacts<Shared, int, 16>;
    static Table table;
    std::atomic<bool> stop{false};
    std::atomic<int> recalled{0};
    const auto claim = [](Shared& object) { return !object.drawing.exchange(true); };
    std::thread draws([&] {
        Table::Reader reader{};
        unsigned random = 1;
        while (!stop) {
            random = random * 1103515245u + 12345u;
            auto& object = objects[(random >> 16) % 48];
            if (!claim(object)) continue;
            const int identity = object.identity;
            if (const auto* known = table.Recall(reader, &object)) {
                assert(*known == identity);
                ++recalled;
            } else {
                bool hit;
                // One name for all: only the held reference tells the objects at one address apart.
                assert(*table.Read(reader, &object, "one name", nullptr, [&] { return identity; }, hit) == identity);
            }
            object.drawing = false;
        }
    });
    Table::Reader reader{};
    unsigned random = 7;
    for (int i = 0; i < 400000 || recalled < 20000; ++i) {
        random = random * 1103515245u + 12345u;
        auto& object = objects[(random >> 16) % 48];
        if (!claim(object)) continue;
        if (object.references == 0) {
            object.identity = i + 1;  // deleted and made anew
        } else if (random % 5 == 0) {
            bool hit;
            const int identity = object.identity;
            table.Read(reader, &object, "one name", nullptr, [&] { return identity; }, hit);
        }
        object.drawing = false;
        if (random % 4099 == 0) table.Clear();
    }
    stop = true;
    draws.join();
    table.Clear();
    for (const auto& object : objects) assert(object.references == 0);
}

int main() {
    Recalled();
    RecalledBesideReleases();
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
    {
        AcceptedTable<std::string> one;
        assert(!one.Find(8, nullptr, 0, nullptr) && !one.Find(8, &d3d, 0, old.get()));
        one.Remember(accepted);
        for (int again = 0; again < 2; ++again) {
            assert(one.Find(8, &d3d, 0, old.get())->source == 12 && one.Find(8, &d3d, 0, old.get())->detail == 3);
            assert(!one.Find(8, &d3d, 1, old.get()));
            assert(!one.Find(8, &other, 0, old.get()));
            assert(!one.Find(8, &d3d, 0, replacement.get()));
        }
        assert(!one.Find(9, &d3d, 0, old.get()));  // explicit invalidation before D3D reuse
        assert(!one.Find(8, &d3d, 0, old.get()));
    }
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
    variants.Remember({9, &d3d, 0, old, 21, 0, 64, 32});
    assert(variants.Find(9, &d3d, 0, old.get())->source == 21);
    assert(variants.Find(9, &d3d, 0, old.get())->width == 64 && variants.Find(9, &d3d, 0, old.get())->height == 32);
    {
        AcceptedTable<std::string> many;
        std::vector<int> textures(600);
        std::vector<std::shared_ptr<const std::string>> names;
        for (int i = 0; i < 9; ++i) names.push_back(std::make_shared<const std::string>("name" + std::to_string(i)));
        const auto source = [](std::size_t texture, std::size_t name, unsigned stage) {
            return static_cast<std::uint64_t>(texture * 100 + name * 10 + stage);
        };
        for (std::size_t i = 0; i < textures.size(); ++i)
            for (std::size_t n = i % 3; n < names.size(); n += 3)
                for (unsigned stage = 0; stage < 2; ++stage)
                    many.Remember({4, &textures[i], stage, names[n], source(i, n, stage), 1, static_cast<unsigned>(i), 7});
        for (int again = 0; again < 2; ++again) {
            for (std::size_t i = 0; i < textures.size(); ++i) {
                for (std::size_t n = 0; n < names.size(); ++n) {
                    for (unsigned stage = 0; stage < 2; ++stage) {
                        const auto* known = many.Find(4, &textures[i], stage, names[n].get());
                        assert((known != nullptr) == (n % 3 == i % 3));
                        assert(!known || (known->source == source(i, n, stage) && known->width == i && known->height == 7));
                    }
                }
            }
        }
    }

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
