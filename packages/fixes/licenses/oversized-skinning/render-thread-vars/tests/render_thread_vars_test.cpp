#include "../source/render_thread_vars.h"

#include <atomic>
#include <cassert>
#include <cstdio>
#include <string>
#include <thread>
#include <vector>

#ifdef NDEBUG
#error The render-thread-vars regression requires assertions.
#endif

// Stand-ins for IMaterialVar and IMaterial: a parameter has a name and the engine's symbol for it; the material counts
// every call that would reach the engine's symbol table.
struct Var {
    std::string name;
    unsigned short symbol;
    const char* GetName() const { return name.c_str(); }
    unsigned short GetNameAsSymbol() const { return symbol; }
};

struct Material {
    std::vector<Var*> params;
    bool nullParams = false;
    bool precached = true;
    std::atomic<int> tableCalls{0};
    Var dummy{"$dummyvar", 999};

    bool IsPrecached() const { return precached; }
    int ShaderParamCount() const { return static_cast<int>(params.size()); }
    Var** GetShaderParams() { return nullParams ? nullptr : params.data(); }
    Var* FindVar(const char* name, bool* found, bool) {
        ++tableCalls;
        for (Var* var : params) {
            if (RenderThreadVars::SameName(var->GetName(), name)) {
                if (found) *found = true;
                return var;
            }
        }
        if (found) *found = false;
        return &dummy;  // the engine answers an unknown name with its dummy variable
    }
    Var* FindVarFast(const char*, unsigned*) { ++tableCalls; return nullptr; }
};

// A stand-in for IMaterialSystem: FindMaterial loads a name it does not have (the load names variables on the
// calling thread); IsMaterialLoaded only looks.
struct MaterialSystem {
    std::vector<std::string> loaded;
    Material found;
    Material error;
    std::atomic<int> loads{0}, finds{0};
    bool IsMaterialLoaded(const char* name) const {
        for (const auto& have : loaded) if (have == name) return true;
        return false;
    }
    Material* FindMaterial(const char* name, const char*, bool) {
        ++finds;
        if (IsMaterialLoaded(name)) return &found;
        ++loads;
        return &error;
    }
};

template<class Body> void OffMainThread(Body body) {
    std::thread worker(body);
    worker.join();
}

int main() {
    Var base{"$basetexture", 10}, bump{"$bumpmap", 11}, detail{"$detail", 12};
    Material world;
    world.params = {&base, &bump, &detail};

    // Before the module records its thread, every caller takes FindVar, as before the patch.
    bool found = false;
    assert(RenderThreadVars::OnMainThread());
    assert(RenderThreadVars::FindVar(&world, "$bumpmap", &found) == &bump && found && world.tableCalls == 1);

    RenderThreadVars::RecordMainThread();
    // The main thread keeps the engine's FindVar, dummy variable included.
    assert(RenderThreadVars::FindVar(&world, "$basetexture2", &found) == &world.dummy && !found);
    assert(world.tableCalls == 2);

    OffMainThread([&] {
        assert(!RenderThreadVars::OnMainThread());
        bool here = false;
        // Found by its own parameter, never through the table.
        assert(RenderThreadVars::FindVar(&world, "$basetexture", &here) == &base && here);
        assert(RenderThreadVars::FindVar(&world, "$detail", &here) == &detail && here);
        // An absent name is null, not the dummy.
        assert(RenderThreadVars::FindVar(&world, "$basetexture2", &here) == nullptr && !here);
        assert(world.tableCalls == 2);

        // The symbol is learned: another material's parameter of the same symbol is found whatever its spelling.
        Var other{"$BaseTexture", 10}, second{"$basetexture2", 13};
        Material blend;
        blend.params = {&second, &other};
        assert(RenderThreadVars::FindVar(&blend, "$basetexture", &here) == &other && here);
        // A text match counts only for a name not learned yet; a learned symbol decides.
        Var impostor{"$detail", 77};
        Material odd;
        odd.params = {&impostor};
        assert(RenderThreadVars::FindVar(&odd, "$detail", &here) == nullptr && !here);
        assert(RenderThreadVars::FindVar(&blend, "$basetexture2", &here) == &second && here);
        assert(blend.tableCalls == 0 && odd.tableCalls == 0);

        // No parameters yet (a material whose variables are not set up), null or empty: nothing.
        Material cold;
        assert(RenderThreadVars::FindVar(&cold, "$basetexture", &here) == nullptr && !here);
        cold.params = {&base};
        cold.nullParams = true;
        assert(RenderThreadVars::FindVar(&cold, "$basetexture", &here) == nullptr && !here);
        assert(RenderThreadVars::FindVar(static_cast<Material*>(nullptr), "$basetexture", &here) == nullptr);
        // Not precached yet: nothing, so nobody reads its texture (and precaches it) from here.
        Material unready;
        unready.params = {&base};
        unready.precached = false;
        assert(RenderThreadVars::FindVar(&unready, "$basetexture", &here) == nullptr && !here);
        unready.precached = true;
        assert(RenderThreadVars::FindVar(&unready, "$basetexture", &here) == &base && here);

        // More names than the cache holds still resolve, by text.
        RenderThreadVars::Symbols few;
        std::vector<Var> many;
        many.reserve(RenderThreadVars::Symbols::Limit + 8);
        Material crowded;
        for (int i = 0; i < RenderThreadVars::Symbols::Limit + 8; ++i) {
            many.push_back(Var{"$p" + std::to_string(i), static_cast<unsigned short>(100 + i)});
        }
        for (Var& var : many) crowded.params.push_back(&var);
        for (int pass = 0; pass < 2; ++pass) {
            for (Var& var : many) assert(RenderThreadVars::Walk(&crowded, var.name.c_str(), few) == &var);
        }
        assert(few.count == RenderThreadVars::Symbols::Limit && crowded.tableCalls == 0);
    });

    // Materials by name: the main thread keeps FindMaterial; elsewhere only a loaded one is asked for, never loaded.
    MaterialSystem system;
    system.loaded = {"concrete/floor"};
    assert(RenderThreadVars::FindMaterial(&system, "concrete/floor", "Other") == &system.found);
    assert(RenderThreadVars::FindMaterial(&system, "missing/one", "Other") == &system.error && system.loads == 1);
    OffMainThread([&] {
        assert(RenderThreadVars::FindMaterial(&system, "concrete/floor", "Other") == &system.found);
        assert(RenderThreadVars::FindMaterial(&system, "missing/one", "Other") == nullptr);
        assert(RenderThreadVars::FindMaterial(&system, static_cast<const char*>(nullptr), "Other") == nullptr);
        assert(RenderThreadVars::FindMaterial(static_cast<MaterialSystem*>(nullptr), "x", "Other") == nullptr);
    });
    assert(system.loads == 1 && system.finds == 3);

    // Each thread learns its own symbols: two threads at once, many lookups, no table call.
    std::atomic<int> hits{0};
    auto hammer = [&] {
        for (int i = 0; i < 20000; ++i) {
            bool here = false;
            if (RenderThreadVars::FindVar(&world, (i & 1) ? "$bumpmap" : "$detail", &here) && here) ++hits;
        }
    };
    std::thread a(hammer), b(hammer);
    a.join();
    b.join();
    assert(hits == 40000 && world.tableCalls == 2);

    assert(RenderThreadVars::SameName("$BUMPMAP", "$bumpmap") && !RenderThreadVars::SameName("$bump", "$bumpmap"));
    assert(!RenderThreadVars::SameName(nullptr, "$bumpmap") && !RenderThreadVars::SameName("$bumpmap", nullptr));
    std::puts("PASS render-thread vars: the main thread keeps FindVar; other threads find a material's own parameter by "
              "its name, then its symbol, with no table call; absent is null; not precached is null; per-thread symbols; a full cache falls "
              "back to text; materials off the main thread only when loaded");
    return 0;
}
