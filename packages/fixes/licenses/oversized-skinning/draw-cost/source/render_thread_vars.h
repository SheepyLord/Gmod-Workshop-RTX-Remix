#pragma once
// Native loader, the twenty-second patch (render-thread-vars): material variables found without the engine's shared
// symbol search off the game's main thread, and materials found there without loading one.
//
// IMaterial::FindVar names its variable through the material system's symbol table (IMaterialVar::FindSymbol), whose
// search keeps the string it looks for in a member of the table while it walks the tree. Two threads searching at
// once can each compare against the other's string and miss. The texture tracker looked up $basetexture,
// $basetexture2, $envmap, $detail and $bumpmap with FindVar on the render thread for binds, so under queued rendering
// (mat_queue_mode 2) the game's own lookups on the main thread missed now and then: Lua's IMaterial:GetTexture
// returned nil for a frame, on any material (the Derma skin's lua/derma/derma_gwen.lua:14 error was one).
//
// On the thread that opened the module, the game's main thread, FindVar is called as before. Any other thread walks
// the material's own parameter list: a name is compared as text until a parameter with it is seen, then by the symbol
// that parameter carries. A parameter's name and symbol are read from the variable; nothing searches the table.
// A material that is not precached yet has no variables there: reading one's texture (GetTextureValue precaches its
// material) would run the engine's precache, whose own FindVar calls search, on this thread. The engine precaches it
// in its Bind, as it does without the fixes.
//
// The twenty-ninth patch (draw-cost): the walk runs for every draw, so it looks first where the name was last found,
// it compares a parameter's text once per symbol, and it passes over the parameters the material's shader declares
// when the name is not one of them (Declared). A name no material of the map has ($basetexture2 on a map without
// blended displacements) was compared with the text of every parameter, a hundred and more, at every bind; each
// GetName() takes the symbol table's lock.
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <string>
#include <thread>
#include <type_traits>
#include <unordered_map>
#include <vector>

namespace RenderThreadVars {


inline std::atomic<std::thread::id>& MainThread() {
    static std::atomic<std::thread::id> id{};
    return id;
}

// GMOD_MODULE_OPEN runs on the game's main thread.
inline void RecordMainThread() { MainThread().store(std::this_thread::get_id(), std::memory_order_release); }

// Before the module records it, every caller takes the engine's FindVar, as before the patch.
inline bool OnMainThread(std::thread::id thread = std::this_thread::get_id()) {
    const std::thread::id main = MainThread().load(std::memory_order_acquire);
    return main == std::thread::id{} || main == thread;
}

inline bool SameName(const char* actual, const char* wanted) {
    if (!actual || !wanted) return false;
    for (; *actual && *wanted; ++actual, ++wanted) {
        const char a = *actual >= 'A' && *actual <= 'Z' ? static_cast<char>(*actual - 'A' + 'a') : *actual;
        const char b = *wanted >= 'A' && *wanted <= 'Z' ? static_cast<char>(*wanted - 'A' + 'a') : *wanted;
        if (a != b) return false;
    }
    return *actual == *wanted;
}

// Symbols that are not the name looked for. A symbol stands for one name for as long as the engine runs: its table only
// grows, so what was once compared as text stays compared.
class OtherSymbols {
    std::vector<std::uint64_t> words;

public:
    bool Has(int symbol) const {
        const auto word = static_cast<std::size_t>(symbol) >> 6;
        return symbol >= 0 && word < words.size() && ((words[word] >> (symbol & 63)) & 1) != 0;
    }
    void Add(int symbol) {
        if (symbol < 0 || symbol > 0xFFFF) return;  // MaterialVarSym_t has 16 bits
        const auto word = static_cast<std::size_t>(symbol) >> 6;
        if (word >= words.size()) words.resize(word + 1);
        words[word] |= std::uint64_t{1} << (symbol & 63);
    }
};

// What a shader declares itself. CMaterial makes a material's parameter list in one go, and makes a new one when the
// material is loaded again or gets another shader: first the shader's own parameters, all of them and in the shader's
// order (GetParamName), then what the material's file adds. A name the shader does not declare can only be among the
// latter, a handful. The shader is known by the address of the name it returns, a constant in its DLL.
struct Declared {
    const char* shader = nullptr;
    int count = 0;   // its own parameters; 0: not known, search the whole list
    int place = -1;  // where it declares the wanted name; -1: it does not
    int last = -1;   // the symbol of its last own parameter, looked at again in each list
};

// The symbols a thread has seen, by the names it asked for. Symbols are never removed from the engine's table, so
// one learned stays right for the session.
struct Symbols {
    static constexpr int Limit = 64;
    struct Entry {
        std::string name;
        int symbol = -1;
        int place = 0;  // where the last material that has the name keeps it: a hint, its symbol is read there each time
        OtherSymbols others;
        std::vector<Declared> shaders;
    };
    Entry entries[Limit];
    int count = 0;

    Entry* For(const char* name) {
        for (int i = 0; i < count; ++i) {
            if (entries[i].name == name) return &entries[i];
        }
        if (count == Limit) return nullptr;  // more names than any caller asks for: compare text
        entries[count].name = name;
        return &entries[count++];
    }
};

inline Symbols& ThreadSymbols() {
    thread_local Symbols symbols;
    return symbols;
}

// For a caller that does not know the engine's shaders: the whole list is searched.
struct NoShaders {
    template<class Var>
    Declared operator()(const char* shader, const char*, Var**, int) const { return {shader}; }
};

// What the engine's shaders declare, read once on the game's main thread and never changed after that: the engine's own
// list of shaders is not read on another thread. A shader that comes later is not in it: its materials are searched whole.
class ShaderTable {
    struct Entry { int count; std::uint64_t names; };
    std::unordered_map<const char*, Entry> shaders;  // by the address of the name a shader returns

    // All names in one number, whatever their case.
    static void Add(std::uint64_t& names, const char* name) {
        for (; *name; ++name) {
            const char c = *name >= 'A' && *name <= 'Z' ? static_cast<char>(*name - 'A' + 'a') : *name;
            names = (names ^ static_cast<unsigned char>(c)) * 1099511628211ull;
        }
        names = (names ^ 0xFF) * 1099511628211ull;
    }

public:
    template<class Shader, class MaterialSystem>
    void Read(const MaterialSystem& system) {
        shaders.clear();
        std::vector<Shader*> all(4096);
        const int total = system.GetShaders(0, static_cast<int>(all.size()), all.data());
        for (int i = 0; i < total && i < static_cast<int>(all.size()); ++i) {
            const char* shader = all[i] ? all[i]->GetName() : nullptr;
            const int count = shader ? all[i]->GetNumParams() : 0;
            if (count <= 0) continue;
            Entry entry{count, 0};
            for (int place = 0; place < count; ++place) {
                const char* name = all[i]->GetParamName(place);
                Add(entry.names, name ? name : "");
            }
            shaders[shader] = entry;
        }
    }

    // What the shader with this name declares, once a material of it has shown a list that begins with exactly that;
    // otherwise nothing is claimed.
    template<class Var>
    Declared Of(const char* shader, const char* wanted, Var** params, int count) const {
        Declared none{shader}, found{shader};
        const auto known = shaders.find(shader);
        if (known == shaders.end() || known->second.count > count) return none;
        std::uint64_t names = 0;
        for (int place = 0; place < known->second.count; ++place) {
            const char* name = params[place] ? params[place]->GetName() : nullptr;
            if (!name) return none;
            Add(names, name);
            if (found.place < 0 && SameName(name, wanted)) found.place = place;
        }
        if (names != known->second.names) return none;
        found.count = known->second.count;
        found.last = params[found.count - 1]->GetNameAsSymbol();
        return found;
    }
};

// The material's own parameter with this name, or null. Never calls FindVar, FindVarFast or the symbol table's search.
template<class Material, class Shaders = NoShaders>
auto Walk(Material* material, Symbols::Entry& wanted, const Shaders& shaders = {})
    -> std::remove_reference_t<decltype(material->GetShaderParams()[0])> {
    if (!material || !material->IsPrecached()) return nullptr;
    const int count = material->ShaderParamCount();
    auto** params = material->GetShaderParams();
    if (!params || count <= 0) return nullptr;
    // A material names a parameter once, so one with the wanted symbol is the one a search finds.
    if (wanted.symbol >= 0 && wanted.place < count) {
        auto* likely = params[wanted.place];
        if (likely && likely->GetNameAsSymbol() == wanted.symbol) return likely;
    }
    int from = 0;
    if constexpr (!std::is_same_v<Shaders, NoShaders>) {
        const char* shader = material->GetShaderName();
        const Declared* own = nullptr;
        for (const auto& known : wanted.shaders) {
            if (known.shader == shader) { own = &known; break; }
        }
        if (!own && wanted.shaders.size() < 64) {
            wanted.shaders.push_back(shaders(shader, wanted.name.c_str(), params, count));
            own = &wanted.shaders.back();
        }
        if (own && own->count > 0 && own->count <= count && params[own->count - 1] &&
            params[own->count - 1]->GetNameAsSymbol() == own->last) {
            if (own->place < 0) {
                from = own->count;
            } else if (auto* declared = params[own->place]; declared && wanted.symbol >= 0 &&
                       declared->GetNameAsSymbol() == wanted.symbol) {
                return declared;
            }
        }
    }
    if (wanted.symbol >= 0) {
        for (int i = from; i < count; ++i) {
            if (params[i] && params[i]->GetNameAsSymbol() == wanted.symbol) {
                wanted.place = i;
                return params[i];
            }
        }
        return nullptr;
    }
    for (int i = from; i < count; ++i) {
        if (!params[i]) continue;
        const int symbol = params[i]->GetNameAsSymbol();
        if (wanted.others.Has(symbol)) continue;
        if (SameName(params[i]->GetName(), wanted.name.c_str())) {
            wanted.symbol = symbol;
            wanted.place = i;
            return params[i];
        }
        wanted.others.Add(symbol);
    }
    return nullptr;
}

template<class Material>
auto Walk(Material* material, const char* name, Symbols& symbols)
    -> std::remove_reference_t<decltype(material->GetShaderParams()[0])> {
    if (!material || !name) return nullptr;
    if (auto* known = symbols.For(name)) return Walk(material, *known);
    Symbols::Entry once;
    once.name = name;
    return Walk(material, once);
}

// FindVar(name, found, false) on the main thread; the parameter walk elsewhere, null when the material has none.
template<class Material>
auto FindVar(Material* material, const char* name, bool* found) -> decltype(material->FindVar(name, found, false)) {
    if (OnMainThread()) return material->FindVar(name, found, false);
    auto* variable = Walk(material, name, ThreadSymbols());
    if (found) *found = variable != nullptr;
    return variable;
}

// A material by name: FindMaterial(name, group, false) on the main thread. Elsewhere only one the material system
// already has: FindMaterial loads a missing material, and loading parses and names its variables (the symbol
// search) on the calling thread. Null for one not loaded, where FindMaterial answered the error material.
template<class MaterialSystem>
auto FindMaterial(MaterialSystem* system, const char* name, const char* group)
    -> decltype(system->FindMaterial(name, group, false)) {
    if (!system || !name) return nullptr;
    if (!OnMainThread() && !system->IsMaterialLoaded(name)) return nullptr;
    return system->FindMaterial(name, group, false);
}

} // namespace RenderThreadVars
