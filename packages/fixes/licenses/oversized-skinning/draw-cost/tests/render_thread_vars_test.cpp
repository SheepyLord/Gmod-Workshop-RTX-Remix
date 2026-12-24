#include "../source/render_thread_vars.h"

#include <atomic>
#include <cassert>
#include <cstdio>
#include <memory>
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
    static inline std::atomic<int> texts{0}, symbols{0};
    const char* GetName() const { ++texts; return name.c_str(); }
    unsigned short GetNameAsSymbol() const { ++symbols; return symbol; }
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

// The twenty-ninth patch (draw-cost): the walk runs for every draw.
static void WalkCost() {
    using namespace RenderThreadVars;
    Symbols::Entry base2;
    base2.name = "$basetexture2";
    std::vector<Var> many;
    many.reserve(400);
    for (int i = 0; i < 120; ++i) many.push_back(Var{"$param" + std::to_string(i), static_cast<unsigned short>(200 + i)});
    Material model, second;
    for (int i = 0; i < 110; ++i) model.params.push_back(&many[static_cast<std::size_t>(i)]);
    for (int i = 10; i < 120; ++i) second.params.push_back(&many[static_cast<std::size_t>(i)]);

    // A name no material has: each symbol's text is read once, whatever the number of materials and draws.
    Var::texts = 0;
    for (int draw = 0; draw < 50; ++draw) assert(!Walk(&model, base2) && !Walk(&second, base2));
    assert(Var::texts == 120 && base2.symbol < 0);

    // A material that has it comes: found by its text, then by its symbol, in every spelling the engine keeps.
    Var blended{"$BaseTexture2", 900};
    Material ground;
    ground.params = {&many[3], &many[4], &blended, &many[5]};
    assert(Walk(&ground, base2) == &blended && base2.symbol == 900 && Var::texts == 121);
    assert(!Walk(&model, base2) && Var::texts == 121);

    // Known: read where the last material had it. Its symbol there decides.
    Var::symbols = 0;
    for (int draw = 0; draw < 100; ++draw) assert(Walk(&ground, base2) == &blended);
    assert(Var::symbols == 100 && Var::texts == 121);
    // Loaded again with its parameters in another order, at the same address: found where it is now.
    ground.params = {&blended, &many[3], &many[4]};
    assert(Walk(&ground, base2) == &blended);
    // Gone, its place taken by another parameter: absent, not the parameter that lies there.
    ground.params = {&many[7], &many[3], &many[4]};
    assert(!Walk(&ground, base2));
    // Fewer parameters than the hinted place, none, or an empty place: nothing is read past the end.
    Var tail{"$basetexture2", 900};
    ground.params = {&many[1], &many[2], &many[3], &many[4], &tail};
    assert(Walk(&ground, base2) == &tail && base2.place == 4);
    ground.params = {&many[1], &blended};
    assert(Walk(&ground, base2) == &blended && base2.place == 1);
    ground.params = {&many[1], nullptr};
    assert(!Walk(&ground, base2));
    ground.params.clear();
    assert(!Walk(&ground, base2));
    ground.params = {&many[1], &blended};
    ground.precached = false;
    assert(!Walk(&ground, base2));

    // Symbols at the edges of the set's words, and what can be no symbol.
    OtherSymbols set;
    for (const int symbol : {0, 63, 64, 4095, 65535}) {
        assert(!set.Has(symbol));
        set.Add(symbol);
        assert(set.Has(symbol));
    }
    assert(!set.Has(1) && !set.Has(62) && !set.Has(65) && !set.Has(65534));
    set.Add(-1);
    set.Add(65536);
    assert(!set.Has(-1) && !set.Has(65536) && !set.Has(1 << 20));

    // The walk by name answers what the full search answers, for every name, on materials whose parameters come and go.
    unsigned random = 3;
    Symbols names;
    for (int round = 0; round < 4000; ++round) {
        Material changing;
        std::vector<int> order;
        for (int i = 0; i < 40; ++i) {
            random = random * 1103515245u + 12345u;
            const int pick = static_cast<int>((random >> 16) % 120);
            bool have = false;
            for (const int other : order) have = have || other == pick;
            if (!have) order.push_back(pick);
        }
        for (const int pick : order) changing.params.push_back(&many[static_cast<std::size_t>(pick)]);
        for (int name = 0; name < 6; ++name) {
            const std::string wanted = "$PARAM" + std::to_string(name * 17);
            Var* expected = nullptr;
            for (Var* var : changing.params) if (SameName(var->name.c_str(), wanted.c_str())) { expected = var; break; }
            assert(Walk(&changing, wanted.c_str(), names) == expected);
        }
    }
}

// What a shader declares itself is passed over; what the material adds is not.
struct Shader {
    std::string name;
    std::vector<std::string> own;
    const char* GetName() const { return name.c_str(); }
    int GetNumParams() const { return static_cast<int>(own.size()); }
    const char* GetParamName(int parameter) const { return own[static_cast<std::size_t>(parameter)].c_str(); }
};
struct ShadedMaterial : Material {
    const Shader* shader = nullptr;
    const char* GetShaderName() const { return shader ? shader->GetName() : nullptr; }
};
struct ShaderSystem {
    std::vector<Shader*> all;
    mutable int asked = 0;
    int GetShaders(int first, int most, Shader** list) const {
        ++asked;
        assert(first == 0);
        int count = 0;
        for (auto* shader : all) if (count < most) list[count++] = shader;
        return count;
    }
};

static void DeclaredParameters() {
    using namespace RenderThreadVars;
    // The engine's table: one symbol for a name in any spelling.
    std::vector<std::string> spelled;
    const auto symbol = [&](const std::string& name) {
        for (std::size_t i = 0; i < spelled.size(); ++i)
            if (SameName(spelled[i].c_str(), name.c_str())) return static_cast<unsigned short>(i);
        spelled.push_back(name);
        return static_cast<unsigned short>(spelled.size() - 1);
    };
    std::vector<std::unique_ptr<Var>> made;
    const auto fill = [&](ShadedMaterial& material, const Shader& shader, const std::vector<std::string>& extras) {
        material.shader = &shader;
        material.params.clear();
        const auto add = [&](const std::string& name) {
            made.push_back(std::unique_ptr<Var>(new Var{name, symbol(name)}));
            material.params.push_back(made.back().get());
        };
        for (const auto& name : shader.own) add(name);
        for (const auto& name : extras) add(name);
    };
    Shader lightmapped{"LightmappedGeneric_DX6", {}}, blended{"WorldVertexTransition_DX6", {}}, detailed{"Other", {}};
    for (auto* shader : {&lightmapped, &blended, &detailed}) {
        for (int i = 0; i < 100; ++i) shader->own.push_back("$" + shader->name + std::to_string(i));
        shader->own[6] = "$basetexture";
    }
    blended.own[30] = "$BASETEXTURE2";
    detailed.own[70] = "$basetexture2";
    Shader hidden = lightmapped;
    ShaderSystem system{{&blended, nullptr, &lightmapped, &detailed}};
    ShaderTable table;
    table.Read<Shader>(system);
    const auto declared = [&](const char* shader, const char* wanted, Var** params, int count) {
        return table.Of(shader, wanted, params, count);
    };
    Symbols::Entry base2;
    base2.name = "$basetexture2";

    ShadedMaterial wall;
    fill(wall, lightmapped, {"$surfaceprop", "%keywords", "$extra"});
    assert(!Walk(&wall, base2, declared));
    assert(base2.shaders.size() == 1 && base2.shaders[0].count == 100 && base2.shaders[0].place == -1);
    Var::texts = Var::symbols = 0;
    for (int draw = 0; draw < 10; ++draw) assert(!Walk(&wall, base2, declared));
    assert(Var::texts == 0 && Var::symbols == 10 * (1 + 3));  // the last own one and what it adds

    // Its file changes and it is loaded again: the very next look finds what it adds, and misses it when it is gone.
    fill(wall, lightmapped, {"$surfaceprop", "$BaseTexture2", "$extra"});
    assert(Walk(&wall, base2, declared) == wall.params[101] && base2.symbol >= 0);
    fill(wall, lightmapped, {"$surfaceprop", "$extra"});
    assert(!Walk(&wall, base2, declared));
    fill(wall, lightmapped, {});
    assert(!Walk(&wall, base2, declared));

    // Another shader, which declares it (IMaterial:SetShader, or its file), then back.
    fill(wall, blended, {"$surfaceprop"});
    assert(Walk(&wall, base2, declared) == wall.params[30] && base2.shaders.size() == 2 && base2.shaders[1].place == 30);
    fill(wall, lightmapped, {"$surfaceprop"});
    assert(!Walk(&wall, base2, declared));
    // Shaders that declare it in different places take turns: each answers from its own place.
    ShadedMaterial door;
    fill(wall, blended, {"$surfaceprop"});
    fill(door, detailed, {"$surfaceprop"});
    assert(Walk(&door, base2, declared) == door.params[70]);
    Var::symbols = 0;
    for (int draw = 0; draw < 10; ++draw) {
        assert(Walk(&wall, base2, declared) == wall.params[30]);
        assert(Walk(&door, base2, declared) == door.params[70]);
    }
    assert(Var::symbols <= 20 * 3 && base2.shaders.size() == 3);  // the last place, the shader's last own one, its place

    // A shader the material system does not list, and one that names itself with nothing: the whole list is searched.
    ShadedMaterial odd;
    fill(odd, hidden, {"$surfaceprop", "$basetexture2"});
    assert(Walk(&odd, base2, declared) == odd.params[101]);
    fill(odd, hidden, {"$surfaceprop"});
    assert(!Walk(&odd, base2, declared));
    assert(base2.shaders.back().shader == hidden.GetName() && base2.shaders.back().count == 0);
    fill(odd, hidden, {"$basetexture2"});
    odd.shader = nullptr;
    assert(Walk(&odd, base2, declared) == odd.params[100]);

    // A material whose list does not begin with its shader's own parameters: nothing is passed over, whether it is the
    // first of its shader or comes later, and whether its list is long enough or not.
    for (const bool first : {true, false}) {
        Symbols::Entry fresh;
        fresh.name = "$basetexture2";
        if (!first) { fill(wall, lightmapped, {}); assert(!Walk(&wall, fresh, declared)); }
        ShadedMaterial strange;
        fill(strange, lightmapped, {"$surfaceprop"});
        std::swap(strange.params[99], strange.params[100]);
        made.push_back(std::unique_ptr<Var>(new Var{"$basetexture2", symbol("$basetexture2")}));
        strange.params[50] = made.back().get();
        assert(Walk(&strange, fresh, declared) == strange.params[50]);
        strange.params.resize(60);
        assert(Walk(&strange, fresh, declared) == strange.params[50]);
        strange.params[50] = nullptr;
        assert(!Walk(&strange, fresh, declared));
    }

    // More shaders than are remembered: the rest is searched whole, and the answers stay right.
    {
        Symbols::Entry crowded;
        crowded.name = "$wanted";
        std::vector<std::unique_ptr<Shader>> shaders;
        ShaderSystem big;
        ShaderTable crowd;
        const auto all = [&](const char* shader, const char* wanted, Var** params, int count) {
            return crowd.Of(shader, wanted, params, count);
        };
        for (int i = 0; i < 80; ++i) {
            shaders.push_back(std::unique_ptr<Shader>(new Shader{"shader" + std::to_string(i), {"$a", "$b", "$c"}}));
            if (i % 3 == 0) shaders.back()->own[static_cast<std::size_t>(i % 2)] = "$Wanted";
            big.all.push_back(shaders.back().get());
        }
        crowd.Read<Shader>(big);
        for (int again = 0; again < 2; ++again) {
            for (int i = 0; i < 80; ++i) {
                ShadedMaterial material;
                const bool added = i % 3 != 0 && i % 5 == 0;
                fill(material, *shaders[static_cast<std::size_t>(i)], added ? std::vector<std::string>{"$x", "$wanted"} : std::vector<std::string>{"$x"});
                Var* expected = i % 3 == 0 ? material.params[static_cast<std::size_t>(i % 2)] : added ? material.params[4] : nullptr;
                assert(Walk(&material, crowded, all) == expected);
            }
        }
        assert(crowded.shaders.size() == 64 && crowded.shaders[1].count == 3);
    }

    // The engine's list was read once. A shader whose names differ in case only is the same shader; other names, or as
    // many in another order, are not what the list promised.
    assert(system.asked == 1);
    {
        Shader upper = lightmapped, turned = lightmapped, shorter = lightmapped;
        for (auto& name : upper.own) for (auto& c : name) c = c >= 'a' && c <= 'z' ? static_cast<char>(c - 'a' + 'A') : c;
        std::swap(turned.own[20], turned.own[21]);
        shorter.own.pop_back();
        for (Shader* shape : {&upper, &turned, &shorter}) {
            ShadedMaterial material;
            fill(material, lightmapped, {"$surfaceprop"});
            ShaderSystem one{{shape}};
            ShaderTable own;
            own.Read<Shader>(one);
            const auto found = own.Of(shape->GetName(), "$basetexture2", material.params.data(), static_cast<int>(material.params.size()));
            assert(found.count == (shape == &upper ? 100 : shape == &shorter ? 99 : 0));
            assert(own.Of(shape->GetName(), "$basetexture2", material.params.data(), 50).count == 0);
            assert(own.Of("elsewhere", "$basetexture2", material.params.data(), 101).count == 0);
        }
    }

    // Any shader, anything added, in any order: the answer is the full search's.
    unsigned random = 11;
    const auto below = [&](int limit) {
        random = random * 1103515245u + 12345u;
        return static_cast<int>((random >> 16) % static_cast<unsigned>(limit));
    };
    Symbols::Entry entries[3];
    entries[0].name = "$basetexture2";
    entries[1].name = "$basetexture";
    entries[2].name = "$surfaceprop";
    for (int round = 0; round < 20000; ++round) {
        const Shader* const shaders[] = {&lightmapped, &blended, &detailed, &hidden};
        ShadedMaterial material;
        const Shader& shader = *shaders[below(4)];
        std::vector<std::string> extras;
        for (const char* name : {"$surfaceprop", "%keywords", "$basetexture2", "$other"}) {
            bool own = false;
            for (const auto& have : shader.own) own = own || SameName(have.c_str(), name);
            if (!own && below(3) == 0) extras.insert(extras.begin() + below(static_cast<int>(extras.size()) + 1), name);
        }
        fill(material, shader, extras);
        auto& wanted = entries[below(3)];
        Var* expected = nullptr;
        for (Var* var : material.params) if (SameName(var->name.c_str(), wanted.name.c_str())) { expected = var; break; }
        assert(Walk(&material, wanted, declared) == expected);
        if (made.size() > 100000) made.clear();
    }
}

int main() {
    WalkCost();
    DeclaredParameters();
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
