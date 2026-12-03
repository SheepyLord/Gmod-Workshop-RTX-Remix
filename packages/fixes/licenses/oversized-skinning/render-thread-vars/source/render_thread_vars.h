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
#include <atomic>
#include <string>
#include <thread>
#include <type_traits>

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

// The symbols a thread has seen, by the names it asked for. Symbols are never removed from the engine's table, so
// one learned stays right for the session.
struct Symbols {
    static constexpr int Limit = 64;
    struct Entry { std::string name; int symbol = -1; };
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

// The material's own parameter with this name, or null. Never calls FindVar, FindVarFast or the symbol table.
template<class Material>
auto Walk(Material* material, const char* name, Symbols& symbols)
    -> std::remove_reference_t<decltype(material->GetShaderParams()[0])> {
    if (!material || !name || !material->IsPrecached()) return nullptr;
    const int count = material->ShaderParamCount();
    auto** params = material->GetShaderParams();
    if (!params || count <= 0) return nullptr;
    Symbols::Entry* known = symbols.For(name);
    if (known && known->symbol >= 0) {
        for (int i = 0; i < count; ++i) {
            if (params[i] && params[i]->GetNameAsSymbol() == known->symbol) return params[i];
        }
        return nullptr;
    }
    for (int i = 0; i < count; ++i) {
        if (params[i] && SameName(params[i]->GetName(), name)) {
            if (known) known->symbol = params[i]->GetNameAsSymbol();
            return params[i];
        }
    }
    return nullptr;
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
