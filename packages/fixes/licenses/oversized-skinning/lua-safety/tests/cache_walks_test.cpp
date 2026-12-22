// GPL-2.0. The security review of 2026-12-21 (the native loader's ADR 0454): regression for source/cache_walks.h. A
// request to clear the texture cache or to drop a material waits while the cache is gone over, and is done once, when the
// outermost walk ends. Compiles alone (no SDK):
//   cl /EHsc /std:c++17 /W4 /WX /UNDEBUG tests/cache_walks_test.cpp
#include <cassert>
#include <iostream>
#include <map>
#include "../source/cache_walks.h"

namespace {

// The tracker's part in it, over a made-up cache.
struct Tracker {
    CacheWalks walks;
    std::map<std::string, int> cache{{"a", 1}, {"b", 2}, {"c", 3}};
    int cleared = 0, dropped = 0;

    void Clear() {
        if (walks.ClearWaits()) return;
        cache.clear();
        ++cleared;
    }
    bool Drop(const std::string& name) {
        if (walks.MaterialWaits(name)) return false;
        ++dropped;
        return cache.erase(name) != 0;
    }
    struct Walk {
        Tracker& tracker;
        explicit Walk(Tracker& t) : tracker(t) { t.walks.Begin(); }
        ~Walk() {
            if (!tracker.walks.End()) return;
            const auto requests = tracker.walks.Take();
            if (requests.clear) tracker.Clear();
            for (const auto& name : requests.materials) tracker.Drop(name);
        }
    };
};

}  // namespace

int main() {
    {  // Nobody walks: a request is done at once, as before.
        Tracker t;
        assert(t.Drop("a") && t.cache.size() == 2 && t.dropped == 1);
        t.Clear();
        assert(t.cache.empty() && t.cleared == 1);
    }
    {  // Lua clears the cache in the middle of a walk: what the walk refers to stays until it ends.
        Tracker t;
        int seen = 0;
        {
            const Tracker::Walk walk(t);
            for (const auto& entry : t.cache) {
                t.Clear();
                assert(!t.Drop(entry.first));
                seen += entry.second;
            }
            assert(t.cache.size() == 3 && t.cleared == 0 && t.dropped == 0);
        }
        assert(seen == 6 && t.cache.empty() && t.cleared == 1);  // once, and the drops went with it
        t.cache["d"] = 4;
        t.Clear();
        assert(t.cache.empty() && t.cleared == 2);  // and nothing waits any more
    }
    {  // Walks inside walks: the outermost end counts. Each material is dropped once.
        Tracker t;
        {
            const Tracker::Walk outer(t);
            auto& kept = t.cache.at("b");
            {
                const Tracker::Walk inner(t);
                assert(!t.Drop("b") && !t.Drop("a") && !t.Drop("b"));
            }
            assert(kept == 2 && t.cache.size() == 3);
        }
        assert(t.cache.size() == 1 && t.cache.count("c") == 1 && t.dropped == 2 && t.cleared == 0);
        {
            const Tracker::Walk walk(t);
        }
        assert(t.dropped == 2);
    }
    std::cout << "PASS cache walks: a clear and a drop wait for the outermost walk, once each, and are done at once without one\n";
    return 0;
}
