// The texture tracker's own source, run against a made-up engine (tracker_world/engine.h), so that two builds of it can
// be compared by what they do: every call to the renderer's API and to the rest of the module, what the tracker holds,
// and the references it keeps, over draws in which materials and textures are changed, loaded again, deleted and made
// anew at the same addresses. Also what a draw costs.
//
//   tracker_world_test --seed 7 --draws 200000 [--render] [--late] [--check] [--log <file>]
//   tracker_world_test --bench [--render]
//
// --render plays the material system's render thread (the game's main thread is another one). Prints one line: the
// trace's sum and the end state's. --late also lets a proxy give or take $basetexture2 while a material is bound, and
// binds materials that are not set up yet: the two builds may then find a texture one draw apart, so such a history is
// judged by the self-check alone (--late --check), which has to name each of these draws and nothing else.
#define _CRT_SECURE_NO_WARNINGS
#include "tracker_world/engine.h"

#include "d3d9_texture_tracker.h"
#include "render_thread_vars.h"
#include "material_pipeline/auto_categorisation/auto_categorisation.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <map>
#include <memory>
#include <new>
#include <set>
#include <thread>
#include <unordered_map>
#include <vector>

IMaterialSystem* materials = nullptr;
remix::Interface* g_remix = nullptr;

namespace {

[[noreturn]] void Fail(const char* what) {
    std::printf("FAIL %s\n", what);
    std::exit(1);
}

struct Random {
    std::uint64_t state;
    std::uint32_t Next() {
        state = state * 6364136223846793005ull + 1442695040888963407ull;
        return static_cast<std::uint32_t>(state >> 33);
    }
    int Below(int limit) { return static_cast<int>(Next() % static_cast<std::uint32_t>(limit)); }
    bool Chance(int percent) { return Below(100) < percent; }
};
Random g_random{1};

// What the tracker does to the rest of the module, as one sum and, on request, as text.
struct Trace {
    std::uint64_t sum = 1469598103934665603ull;
    std::uint64_t events = 0;
    std::FILE* log = nullptr;
    void Add(const char* format, ...) {
        char line[512];
        va_list args;
        va_start(args, format);
        const int length = std::vsnprintf(line, sizeof(line), format, args);
        va_end(args);
        for (int i = 0; i < length && i < static_cast<int>(sizeof(line)) - 1; ++i) {
            sum ^= static_cast<unsigned char>(line[i]);
            sum *= 1099511628211ull;
        }
        ++events;
        if (log) std::fprintf(log, "%s\n", line);
    }
};
Trace g_trace;

// Memory as the engine's pools hand it out: what was freed last comes back first.
template<class T, std::size_t Extra = 0>
struct Pool {
    std::vector<void*> free;
    std::vector<std::unique_ptr<unsigned char[]>> blocks;
    void* Take() {
        if (free.empty()) {
            constexpr std::size_t size = (sizeof(T) + Extra + 15) / 16 * 16;
            blocks.emplace_back(new unsigned char[size * 64 + 16]);
            auto* first = reinterpret_cast<unsigned char*>((reinterpret_cast<std::uintptr_t>(blocks.back().get()) + 15) / 16 * 16);
            for (int i = 63; i >= 0; --i) free.push_back(first + i * size);
        }
        void* block = free.back();
        free.pop_back();
        return block;
    }
    template<class... Args> T* New(Args&&... args) { return new (Take()) T(std::forward<Args>(args)...); }
    void Delete(T* object) {
        object->~T();
        std::memset(static_cast<void*>(object), 0xDD, sizeof(T));
        free.push_back(object);
    }
};

struct Names {
    std::deque<std::string> text;
    std::map<std::string, unsigned short> known;
    static std::string Lower(std::string name) {
        for (auto& c : name) c = c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c;
        return name;
    }
    unsigned short Symbol(const std::string& name) {
        const auto lower = Lower(name);
        const auto at = known.find(lower);
        if (at != known.end()) return at->second;
        text.push_back(name);
        const auto symbol = static_cast<unsigned short>(text.size() - 1);
        known[lower] = symbol;
        return symbol;
    }
    const char* Text(unsigned short symbol) const { return text[symbol].c_str(); }
};
Names g_names;      // materials, textures, groups: the engine's CUtlSymbol table
Names g_variables;  // the material variables' own table

int g_nextTexture = 0;

struct D3DTexture final : IDirect3DTexture9 {
    int id = ++g_nextTexture;
    int width, height, references = 1;
    bool cube;
    std::uint64_t hash;
    int hashAfter;  // how often the renderer still answers 0
    D3DTexture(int w, int h, bool isCube, std::uint64_t contents, int late)
        : width(w), height(h), cube(isCube), hash(contents), hashAfter(late) {}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, void**) override { return E_NOTIMPL; }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++references; }
    ULONG STDMETHODCALLTYPE Release() override;
    HRESULT STDMETHODCALLTYPE GetDevice(IDirect3DDevice9**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetPrivateData(REFGUID, const void*, DWORD, DWORD) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetPrivateData(REFGUID, void*, DWORD*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE FreePrivateData(REFGUID) override { return E_NOTIMPL; }
    DWORD STDMETHODCALLTYPE SetPriority(DWORD) override { return 0; }
    DWORD STDMETHODCALLTYPE GetPriority() override { return 0; }
    void STDMETHODCALLTYPE PreLoad() override {}
    D3DRESOURCETYPE STDMETHODCALLTYPE GetType() override { return cube ? D3DRTYPE_CUBETEXTURE : D3DRTYPE_TEXTURE; }
    DWORD STDMETHODCALLTYPE SetLOD(DWORD) override { return 0; }
    DWORD STDMETHODCALLTYPE GetLOD() override { return 0; }
    DWORD STDMETHODCALLTYPE GetLevelCount() override { return 1; }
    HRESULT STDMETHODCALLTYPE SetAutoGenFilterType(D3DTEXTUREFILTERTYPE) override { return D3D_OK; }
    D3DTEXTUREFILTERTYPE STDMETHODCALLTYPE GetAutoGenFilterType() override { return D3DTEXF_NONE; }
    void STDMETHODCALLTYPE GenerateMipSubLevels() override {}
    HRESULT STDMETHODCALLTYPE GetLevelDesc(UINT, D3DSURFACE_DESC* description) override {
        *description = {};
        description->Width = static_cast<UINT>(width);
        description->Height = static_cast<UINT>(height);
        return D3D_OK;
    }
    HRESULT STDMETHODCALLTYPE GetSurfaceLevel(UINT, IDirect3DSurface9**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE LockRect(UINT, D3DLOCKED_RECT*, const RECT*, DWORD) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE UnlockRect(UINT) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE AddDirtyRect(const RECT*) override { return E_NOTIMPL; }
};
Pool<D3DTexture> g_d3dPool;
int g_d3dAlive = 0;
ULONG D3DTexture::Release() {
    if (references <= 0) Fail("a D3D texture released once too often");
    if (--references > 0) return static_cast<ULONG>(references);
    --g_d3dAlive;
    g_d3dPool.Delete(this);
    return 0;
}

struct Texture final : ITexture {
    unsigned short name;
    int width, height, references = 0;
    bool error = false;
    std::vector<D3DTexture*> frames;
    std::size_t frame = 0;
    Texture(unsigned short symbol, int w, int h) : name(symbol), width(w), height(h) {}
    const char* GetName() const override { return g_names.Text(name); }
    bool IsError() const override { return error; }
    int GetActualWidth() const override { return width; }
    int GetActualHeight() const override { return height; }
    void IncrementReferenceCount() override { ++references; }
    void DecrementReferenceCount() override {
        if (--references < 0) Fail("a texture's reference let go once too often");
    }
    D3DTexture* Current() const { return frames[frame]; }
};
Pool<Texture> g_texturePool;
Texture* g_errorTexture = nullptr;

struct Variable final : IMaterialVar {
    unsigned short name;
    Texture* texture = nullptr;
    explicit Variable(unsigned short symbol) : name(symbol) {}
    // The engine answers an undefined variable with its error texture.
    ITexture* GetTextureValue() override { return texture ? texture : g_errorTexture; }
    const char* GetName() const override { return g_variables.Text(name); }
    unsigned short GetNameAsSymbol() const override { return name; }
};
Pool<Variable> g_variablePool;

struct Shader final : IShader {
    std::string name;
    std::vector<unsigned short> parameters;
    bool listed = true;
    Shader(const char* called) : name(called) {}
    const char* GetName() const override { return name.c_str(); }
    int GetNumParams() const override { return static_cast<int>(parameters.size()); }
    const char* GetParamName(int parameter) const override {
        return g_variables.Text(parameters[static_cast<std::size_t>(parameter)]);
    }
};
std::vector<Shader> g_shaders;

struct ParameterBlock { IMaterialVar* slots[255]; };
Pool<ParameterBlock> g_blockPool;

struct Material;
struct QueuedMaterial final : IMaterial {
    Material* real = nullptr;
    const char* GetName() const override;
    const char* GetTextureGroupName() const override;
    bool InMaterialPage() override;
    IMaterial* GetMaterialPage() override;
    IMaterialVar* FindVar(const char* name, bool* found, bool complain) override;
    IMaterialVar* FindVarFast(const char* name, unsigned* token) override;
    void IncrementReferenceCount() override;
    void DecrementReferenceCount() override;
    int ShaderParamCount() const override;
    IMaterialVar** GetShaderParams() override;
    bool IsErrorMaterial() const override { return false; }
    const char* GetShaderName() const override;
    bool IsPrecached() const override;
};

struct Material final : IMaterial {
    unsigned short name, group;
    int shader, references = 0;
    bool precached = false;
    ParameterBlock* block = nullptr;
    int count = 0;
    Material* page = nullptr;  // a part of a material page draws from its parent's texture
    std::vector<std::string> extras;
    QueuedMaterial queued;
    // what its file says
    Texture *base = nullptr, *base2 = nullptr, *envmap = nullptr, *detail = nullptr, *bump = nullptr;
    int proxy = 0;

    Material(unsigned short symbol, unsigned short groupSymbol, int shaderIndex)
        : name(symbol), group(groupSymbol), shader(shaderIndex) { queued.real = this; }

    Variable* Find(const char* wanted) const {
        const auto at = g_variables.known.find(Names::Lower(wanted));
        if (at == g_variables.known.end()) return nullptr;
        for (int i = count - 1; i >= 0; --i)
            if (static_cast<Variable*>(block->slots[i])->name == at->second) return static_cast<Variable*>(block->slots[i]);
        return nullptr;
    }
    void Give(const char* parameter, Texture* texture) {
        if (auto* variable = Find(parameter)) variable->texture = texture;
    }
    void Precache() {
        if (precached || page) { precached = true; return; }
        block = g_blockPool.New();
        count = 0;
        for (const auto symbol : g_shaders[static_cast<std::size_t>(shader)].parameters)
            block->slots[count++] = g_variablePool.New(symbol);
        for (const auto& extra : extras) {
            for (int i = 0; i < count; ++i)
                if (block->slots[i]->GetNameAsSymbol() == g_variables.Symbol(extra)) Fail("a parameter is in a material's list twice");
            block->slots[count++] = g_variablePool.New(g_variables.Symbol(extra));
        }
        precached = true;
        Give("$basetexture", base);
        Give("$basetexture2", base2);
        Give("$envmap", envmap);
        Give("$detail", detail);
        Give("$bumpmap", bump);
    }
    void Uncache() {
        if (!precached) return;
        precached = false;
        if (!block) return;
        for (int i = 0; i < count; ++i) g_variablePool.Delete(static_cast<Variable*>(block->slots[i]));
        g_blockPool.Delete(block);
        block = nullptr;
        count = 0;
    }

    const char* GetName() const override { return g_names.Text(name); }
    const char* GetTextureGroupName() const override { return g_names.Text(group); }
    bool InMaterialPage() override { return page != nullptr; }
    IMaterial* GetMaterialPage() override { return page; }
    IMaterialVar* FindVar(const char* wanted, bool* found, bool) override {
        Precache();
        Material* owner = page ? page : this;
        owner->Precache();
        auto* variable = owner->Find(wanted);
        if (found) *found = variable != nullptr;
        static Variable dummy(g_variables.Symbol("$dummyvar"));
        return variable ? variable : &dummy;
    }
    IMaterialVar* FindVarFast(const char* wanted, unsigned*) override {
        Precache();
        Material* owner = page ? page : this;
        owner->Precache();
        return owner->Find(wanted);
    }
    void IncrementReferenceCount() override { ++references; }
    void DecrementReferenceCount() override {
        if (--references < 0) Fail("a material's reference let go once too often");
    }
    int ShaderParamCount() const override { return page ? page->count : count; }
    IMaterialVar** GetShaderParams() override {
        auto* own = page ? page->block : block;
        return own ? own->slots : nullptr;
    }
    bool IsErrorMaterial() const override { return false; }
    const char* GetShaderName() const override { return g_shaders[static_cast<std::size_t>(shader)].name.c_str(); }
    bool IsPrecached() const override { return precached; }
};
const char* QueuedMaterial::GetName() const { return real->GetName(); }
const char* QueuedMaterial::GetTextureGroupName() const { return real->GetTextureGroupName(); }
bool QueuedMaterial::InMaterialPage() { return real->InMaterialPage(); }
IMaterial* QueuedMaterial::GetMaterialPage() { return real->GetMaterialPage(); }
IMaterialVar* QueuedMaterial::FindVar(const char* name, bool* found, bool complain) { return real->FindVar(name, found, complain); }
IMaterialVar* QueuedMaterial::FindVarFast(const char* name, unsigned* token) { return real->FindVarFast(name, token); }
void QueuedMaterial::IncrementReferenceCount() { real->IncrementReferenceCount(); }
void QueuedMaterial::DecrementReferenceCount() { real->DecrementReferenceCount(); }
int QueuedMaterial::ShaderParamCount() const { return real->ShaderParamCount(); }
IMaterialVar** QueuedMaterial::GetShaderParams() { return real->GetShaderParams(); }
const char* QueuedMaterial::GetShaderName() const { return real->GetShaderName(); }
bool QueuedMaterial::IsPrecached() const { return real->IsPrecached(); }

Pool<Material> g_materialPool;
bool g_late = false;

struct Context final : IMatRenderContext {
    Material* current = nullptr;
    void Bind(IMaterial* bound, void* real) override {
        (void)bound;
        current = static_cast<Material*>(real);  // the world hands the real one over beside the pointer the game binds
        if (!current) return;
        current->Precache();
        if (current->page) current->page->Precache();
        if (current->proxy == 1 && current->base) {  // an animated texture's proxy
            current->base->frame = (current->base->frame + 1) % current->base->frames.size();
        } else if (current->proxy == 2 && g_late) {  // Lua that gives and takes the second base
            if (auto* second = current->Find("$basetexture2")) second->texture = second->texture ? nullptr : current->base2;
        }
    }
    IMaterial* GetCurrentMaterial() override { return current; }
};
Context g_context;

struct System final : IMaterialSystem {
    std::vector<Material*>* all = nullptr;
    IMatRenderContext* GetRenderContext() override { return &g_context; }
    int GetShaders(int first, int most, IShader** list) const override {
        int found = 0;
        for (auto& shader : g_shaders) if (shader.listed && first-- <= 0 && found < most) list[found++] = &shader;
        return found;
    }
    IMaterial* FindMaterial(const char* name, const char*, bool) override {
        for (auto* material : *all) if (std::strcmp(material->GetName(), name) == 0) return material;
        return nullptr;
    }
    bool IsMaterialLoaded(const char* name) override { return FindMaterial(name, "", false) != nullptr; }
};
System g_system;

struct Device { void** table; };
void* g_deviceTable[120] = {};
Device g_device{g_deviceTable};
std::uint64_t g_reachedDevice = 0;
HRESULT STDMETHODCALLTYPE DeviceSetTexture(IDirect3DDevice9*, DWORD, IDirect3DBaseTexture9*) {
    ++g_reachedDevice;
    return D3D_OK;
}

__declspec(noinline) void Bind(IMatRenderContext* context, IMaterial* bound, Material* real) { context->Bind(bound, real); }
__declspec(noinline) void Set(DWORD stage, D3DTexture* texture) {
    using Call = HRESULT(STDMETHODCALLTYPE*)(IDirect3DDevice9*, DWORD, IDirect3DBaseTexture9*);
    reinterpret_cast<Call>(g_deviceTable[65])(reinterpret_cast<IDirect3DDevice9*>(&g_device), stage, texture);
}

std::map<std::string, std::set<std::string>> g_lists;
std::map<std::uint64_t, std::uint32_t> g_flags;
std::set<std::string> g_mismatches;
int g_changedDuringBind = 0;

} // namespace

void Msg(const char* format, ...) {
    char line[1024];
    va_list args;
    va_start(args, format);
    std::vsnprintf(line, sizeof(line), format, args);
    va_end(args);
    if (std::strstr(line, "bind cache mismatch")) {
        if (g_late && std::strstr(line, "$basetexture2 changed during the bind")) ++g_changedDuringBind;
        else g_mismatches.insert(line);
    }
    if (std::strstr(line, "; repeat hits ")) std::fputs(line, stderr);
}
void Warning(const char* format, ...) { (void)format; }
unsigned long long TestTicks() {
    static unsigned long long now = 0;
    return now += 2000;
}

remix::Result<std::uint64_t> remix::Interface::dxvk_GetTextureHash(IDirect3DTexture9* texture) {
    auto* real = static_cast<D3DTexture*>(texture);
    if (real->references <= 0) Fail("the renderer asked about a texture that is gone");
    std::uint64_t answer = real->hash;
    if (real->hashAfter > 0) { --real->hashAfter; answer = 0; }
    g_trace.Add("hash %d %llx", real->id, static_cast<unsigned long long>(answer));
    return answer;
}
void remix::Interface::AddTextureHash(const char* list, const char* hash) {
    g_trace.Add("add %s %s", list, hash);
    g_lists[list].insert(hash);
}
void remix::Interface::RemoveTextureHash(const char* list, const char* hash) {
    g_trace.Add("remove %s %s", list, hash);
    g_lists[list].erase(hash);
}

namespace MaterialPipeline {
void Pipeline::OnNewMaterialDetected(const std::string& name, std::uint64_t hash, IDirect3DTexture9* texture) {
    g_trace.Add("new %s %llx %d", name.c_str(), static_cast<unsigned long long>(hash), static_cast<D3DTexture*>(texture)->id);
    // A particle or a decal, as the categoriser would find them.
    if (hash % 11 == 0) D3D9TextureTracker::Instance().ApplyCategoryToHash(hash, AutoCategorisation::CategoryFlags::PARTICLE, name.c_str());
}
namespace AutoCategorisation {
std::uint32_t DetectAndApply(const std::string& name, IMaterial*, IDirect3DTexture9* texture) {
    g_trace.Add("detect %s %d", name.c_str(), static_cast<D3DTexture*>(texture)->id);
    return 0;
}
bool ApplyKnownCategoryToTexture(const std::string& name, IDirect3DTexture9* texture) {
    g_trace.Add("known %s %d", name.c_str(), static_cast<D3DTexture*>(texture)->id);
    return false;
}
bool IsIntrinsicDecalMaterial(const std::string& name, IMaterial*) {
    g_trace.Add("decal? %s", name.c_str());
    // Reading a material can run Lua, and Lua can ask the tracker to forget things (CacheWalks).
    if (g_random.Chance(1)) D3D9TextureTracker::Instance().InvalidateMaterialCache(name.c_str());
    if (g_random.Below(400) == 0) D3D9TextureTracker::Instance().ClearCache();
    return name.find("decal") != std::string::npos;
}
void ApplyForceAlbedoIfNeeded(std::uint64_t hash, const std::string& name) {
    g_trace.Add("albedo %llx %s", static_cast<unsigned long long>(hash), name.c_str());
}
void ReconcileHashCategories(std::uint64_t hash) { g_trace.Add("reconcile %llx", static_cast<unsigned long long>(hash)); }
void SetWorldTextureNames(const std::vector<std::string>& names) { g_trace.Add("world %zu", names.size()); }
void ClearWorldTextureNames() { g_trace.Add("world 0"); }
void SetHashCategoryFlags(std::uint64_t hash, std::uint32_t flags) {
    g_trace.Add("flags %llx %x", static_cast<unsigned long long>(hash), flags);
    g_flags[hash] = flags;
}
bool GetHashCategoryFlags(std::uint64_t hash, std::uint32_t* flags) {
    const auto at = g_flags.find(hash);
    if (at == g_flags.end()) return false;
    *flags = at->second;
    return true;
}
int RetryPendingCategories() { g_trace.Add("retry"); return 0; }
}
}

namespace {

struct World {
    std::vector<Material*> all;
    std::vector<Texture*> textures;
    std::vector<D3DTexture*> lightmaps;
    int named = 0;
    bool render = false;

    std::string Fresh(const char* prefix) { return prefix + std::to_string(named++); }

    D3DTexture* NewD3D(int width, int height, bool cube = false) {
        ++g_d3dAlive;
        const std::uint64_t contents = 0x1000 + static_cast<std::uint64_t>(g_random.Below(4000));
        const int late = g_random.Chance(30) ? g_random.Below(400) : 0;
        return g_d3dPool.New(width, height, cube, contents, late);
    }
    Texture* NewTexture(const std::string& name, int frames, bool cube = false) {
        const int width = 32 << g_random.Below(4), height = 32 << g_random.Below(4);
        auto* texture = g_texturePool.New(g_names.Symbol(name), width, height);
        for (int i = 0; i < frames; ++i) texture->frames.push_back(NewD3D(width, height, cube));
        textures.push_back(texture);
        return texture;
    }
    Texture* Any() { return textures[static_cast<std::size_t>(g_random.Below(static_cast<int>(textures.size())))]; }
    Texture* Maybe(int percent) { return g_random.Chance(percent) ? Any() : nullptr; }

    void FillIn(Material* material) {
        material->base = Maybe(92);
        material->base2 = Maybe(35);
        material->envmap = Maybe(30);
        material->detail = Maybe(25);
        material->bump = Maybe(30);
        material->proxy = g_random.Below(12) == 0 ? 1 : g_random.Below(10) == 0 ? 2 : 0;
        material->extras.clear();
        for (int i = g_random.Below(5); i > 0; --i) material->extras.push_back("$extra" + std::to_string(g_random.Below(40) * 8 + i));
        if (g_random.Below(12) == 0) material->extras.push_back(g_random.Chance(50) ? "$basetexture2" : "$envmap");
        std::set<std::string> have;
        // One list never holds a name twice, however it is spelled: the engine drops the second one.
        for (const auto symbol : g_shaders[static_cast<std::size_t>(material->shader)].parameters) have.insert(Names::Lower(g_variables.Text(symbol)));
        std::vector<std::string> unique;
        for (const auto& extra : material->extras) if (have.insert(Names::Lower(extra)).second) unique.push_back(extra);
        material->extras = unique;
    }
    Material* NewMaterial() {
        static const char* const prefixes[] = {"models/thing", "world/brick", "Decals/Mark", "nature/blend_", "effects/spark"};
        static const char* const off[] = {"vgui/icon", "__vgui_texture_", "gui/panel", "spawnicons/a"};
        const bool scene = g_random.Chance(88);
        const std::string name = Fresh(scene ? prefixes[g_random.Below(5)] : off[g_random.Below(4)]);
        auto* material = g_materialPool.New(g_names.Symbol(name),
            g_names.Symbol(g_random.Below(25) == 0 ? "VGUI textures" : "Model textures"), g_random.Below(static_cast<int>(g_shaders.size())));
        FillIn(material);
        if (scene && !all.empty() && g_random.Below(12) == 0) {
            auto* parent = all[static_cast<std::size_t>(g_random.Below(static_cast<int>(all.size())))];
            if (!parent->page) material->page = parent;
        }
        all.push_back(material);
        return material;
    }

    void Begin(int count) {
        const char* const common[] = {"$flags", "$flags_defined", "$flags2", "$flags_defined2", "$color", "$alpha",
                                      "$basetexture", "$frame", "$basetexturetransform"};
        const auto shader = [&](const char* name, std::initializer_list<const char*> own, int more) {
            Shader made(name);
            for (const char* parameter : common) made.parameters.push_back(g_variables.Symbol(parameter));
            for (int i = 0; i < more / 2; ++i) made.parameters.push_back(g_variables.Symbol(std::string("$") + name + std::to_string(i)));
            for (const char* parameter : own) made.parameters.push_back(g_variables.Symbol(parameter));
            for (int i = more / 2; i < more; ++i) made.parameters.push_back(g_variables.Symbol(std::string("$") + name + std::to_string(i)));
            g_shaders.push_back(made);
        };
        shader("VertexLitGeneric", {"$envmap", "$bumpmap", "$detail"}, 110);
        shader("UnlitGeneric", {"$detail", "$envmap"}, 40);
        shader("LightmappedGeneric", {"$envmap", "$bumpmap", "$BaseTexture2", "$detail"}, 95);
        shader("WorldVertexTransition", {"$basetexture2", "$detail"}, 60);
        shader("Refract", {"$bumpmap"}, 30);
        g_shaders.back().listed = false;  // the material system does not name it: its materials are searched whole
        g_errorTexture = g_texturePool.New(g_names.Symbol("error"), 32, 32);
        g_errorTexture->frames.push_back(NewD3D(32, 32));
        for (int i = 0; i < count / 2 + 8; ++i) NewTexture(Fresh("textures/t"), g_random.Below(8) == 0 ? 3 : 1, g_random.Below(15) == 0);
        for (int i = 0; i < 6; ++i) lightmaps.push_back(NewD3D(512, 256));
        for (int i = 0; i < count; ++i) NewMaterial();
        g_system.all = &all;
        materials = &g_system;
        g_deviceTable[65] = reinterpret_cast<void*>(&DeviceSetTexture);
        static remix::Interface renderer;
        g_remix = &renderer;
    }

    // One material's draw as the shaders make it: the base (or the environment), a lightmap, a second base or a detail
    // on the next stages, now and then a second pass or a texture that belongs to nobody.
    void Draw(Material* material) {
        if (!g_late) material->Precache();
        if (!g_late && material->page) material->page->Precache();
        IMaterial* bound = g_random.Chance(50) ? static_cast<IMaterial*>(&material->queued) : material;
        if (g_random.Below(40) != 0) Bind(&g_context, bound, material);
        else g_context.current = material;  // bound where the tracker does not see it
        Material* owner = material->page ? material->page : material;
        const auto value = [&](const char* name) -> Texture* {
            auto* variable = owner->precached && owner->block ? owner->Find(name) : nullptr;
            return variable && variable->texture ? variable->texture : nullptr;
        };
        Texture* base = value("$basetexture");
        if (!base) base = value("$envmap");
        Set(0, (base ? base : g_errorTexture)->Current());
        Texture* second = value("$basetexture2");
        Texture* detail = value("$detail");
        const int shader = owner->shader;
        if (shader == 3 && second) Set(1, second->Current());
        else if (shader == 2) Set(1, lightmaps[static_cast<std::size_t>(g_random.Below(6))]);
        else if (shader < 2 && detail) Set(1, detail->Current());
        else if (g_random.Chance(30)) Set(1, nullptr);
        if (shader == 2 && detail && !value("$bumpmap")) Set(2, detail->Current());
        if (g_random.Below(8) == 0) Set(static_cast<DWORD>(g_random.Below(5)), g_random.Chance(50) ? Any()->Current() : nullptr);
        if (shader == 2 && detail && value("$bumpmap")) {
            Set(0, detail->Current());
            Set(1, detail->Current());
        }
    }

    void DropFrames(Texture* texture) {
        for (auto* frame : texture->frames) frame->Release();
        texture->frames.clear();
        texture->frame = 0;
    }
    void Delete(std::size_t index) {
        auto* material = all[index];
        for (auto* other : all) if (other->page == material) return;
        if (material->references != 0) return;  // the engine deletes nothing that is held
        if (g_context.current == material) g_context.current = nullptr;
        material->Uncache();
        g_materialPool.Delete(material);
        all[index] = all.back();
        all.pop_back();
    }

    void Event(ICvar& console) {
        auto& tracker = D3D9TextureTracker::Instance();
        auto* material = all[static_cast<std::size_t>(g_random.Below(static_cast<int>(all.size())))];
        switch (g_random.Below(14)) {
        case 0:  // Lua: IMaterial:SetTexture
            if (material->precached && material->block) material->Give("$basetexture", Any());
            break;
        case 1:  // a material loaded again, its file as it was
        case 2: {  // or changed: other parameters where the old ones were
            material->Uncache();
            if (g_random.Chance(60) && !material->page) {
                material->shader = g_random.Below(static_cast<int>(g_shaders.size()));
                FillIn(material);
            }
            if (g_random.Chance(50)) material->Precache();
            break;
        }
        case 3: {  // a texture loaded again: new pictures, perhaps another size, perhaps missing
            auto* texture = Any();
            const std::size_t frames = texture->frames.size();
            const bool cube = texture->frames[0]->cube;
            DropFrames(texture);
            if (g_random.Chance(50)) { texture->width = 32 << g_random.Below(4); texture->height = 32 << g_random.Below(4); }
            texture->error = g_random.Below(10) == 0;
            for (std::size_t i = 0; i < frames; ++i) texture->frames.push_back(NewD3D(texture->width, texture->height, cube));
            break;
        }
        case 4:
        case 5: {  // a panel's material goes, another takes its place
            for (std::size_t i = 0; i < all.size(); ++i)
                if (all[i]->GetName()[0] == '_' || std::strncmp(all[i]->GetName(), "vgui/", 5) == 0) { Delete(i); break; }
            NewMaterial();
            break;
        }
        case 6: {  // the material system lets go of what nobody holds after the tracker forgot everything
            if (g_random.Below(12) != 0) break;
            tracker.ClearCache();
            for (int i = 0; i < 10; ++i) Delete(static_cast<std::size_t>(g_random.Below(static_cast<int>(all.size()))));
            for (int i = 0; i < 10; ++i) NewMaterial();
            break;
        }
        case 7: tracker.InvalidateMaterialCache(material->GetName()); break;
        case 8:
            if (g_random.Below(20) == 0) {
                std::vector<std::string> names;
                for (int i = 0; i < 20; ++i) names.push_back(all[static_cast<std::size_t>(g_random.Below(static_cast<int>(all.size())))]->GetName());
                tracker.SetWorldTextureNames(names);
                tracker.RecheckWorldTextures();
            }
            break;
        case 9:
            if (g_random.Below(30) == 0) tracker.RegisterBSPWorldMaterial(material->GetName());
            break;
        case 10:
            if (g_random.Below(60) == 0) tracker.RescanAllMaterials();
            break;
        case 11:  // the console switch
            if (g_random.Below(40) == 0 && console.changed) {
                console.cache.value = !console.cache.value;
                struct Name final : IConVar { const char* GetName() const override { return "rtx_texture_bind_cache"; } } name;
                console.changed(&name, "", 0);
                if (!console.cache.value) { console.cache.value = true; if (g_random.Chance(70)) console.changed(&name, "", 0); }
            }
            break;
        default: break;
        }
    }

    // What the tracker holds, without addresses.
    void Dump(Trace& trace) {
        auto& tracker = D3D9TextureTracker::Instance();
        std::vector<std::string> lines;
        for (const auto& entry : tracker.DumpAllTextureHashes())
            lines.push_back(std::get<0>(entry) + " " + std::to_string(static_cast<D3DTexture*>(static_cast<IDirect3DTexture9*>(std::get<1>(entry)))->id));
        std::sort(lines.begin(), lines.end());
        for (const auto& line : lines) trace.Add("held %s", line.c_str());
        for (const auto& list : g_lists) for (const auto& hash : list.second) trace.Add("listed %s %s", list.first.c_str(), hash.c_str());
        for (std::uint64_t hash = 0x1000; hash < 0x1000 + 4000; ++hash) {
            std::uint32_t flags = 0;
            if (tracker.GetHashCategoryFlags(hash, &flags)) trace.Add("category %llx %x", static_cast<unsigned long long>(hash), flags);
        }
        trace.Add("pending %zu %zu alive %d", tracker.GetPendingCount(), tracker.GetPendingHashResolutionCount(), g_d3dAlive);
    }

    void End() {
        D3D9TextureTracker::Instance().Shutdown();
        for (auto* material : all) if (material->references != 0) Fail("a material is still held after the tracker's end");
        for (auto* texture : textures) if (texture->references != 0) Fail("a texture is still held after the tracker's end");
        for (auto* texture : textures) DropFrames(texture);
        for (auto* lightmap : lightmaps) lightmap->Release();
        g_errorTexture->Current()->Release();
        if (g_d3dAlive != 0) Fail("a D3D texture is still held after the tracker's end");
    }
};

int Play(std::uint64_t seed, int draws, bool check) {
    g_random.state = seed * 7919 + 17;
    World world;
    world.Begin(160);
    ICvar console;
    auto& tracker = D3D9TextureTracker::Instance();
    if (!tracker.Initialize(reinterpret_cast<IDirect3DDevice9Ex*>(&g_device))) Fail("the tracker did not start");
    D3D9TextureTracker::RegisterBindControls(&console);
    if (check) {
        console.check.value = true;
        struct Name final : IConVar { const char* GetName() const override { return "rtx_texture_bind_cache_check"; } } name;
        console.changed(&name, "", 0);
    }
    std::vector<Material*> frame;
    for (int drawn = 0; drawn < draws;) {
        if (g_random.Chance(40)) world.Event(console);
        // A few materials drawn again and again, as a view does.
        frame.clear();
        for (int i = 0; i < 12; ++i) frame.push_back(world.all[static_cast<std::size_t>(g_random.Below(static_cast<int>(world.all.size())))]);
        for (int again = 0; again < 3; ++again) for (auto* material : frame) { world.Draw(material); ++drawn; }
        if (g_random.Below(200) == 0 && !g_late) world.Dump(g_trace);
    }
    // Everything once more without a change, so that nothing is left to find.
    for (auto* material : world.all) { material->proxy = 0; material->Precache(); }
    for (int again = 0; again < 40; ++again) for (auto* material : world.all) world.Draw(material);
    for (int again = 0; again < 60000; ++again) Set(4, nullptr);
    Trace end;
    end.log = g_trace.log;
    world.Dump(end);
    console.command->run(CCommand{});
    D3D9TextureTracker::UnregisterBindControls();
    const auto reached = g_reachedDevice;
    world.End();
    std::printf("trace %016llx %llu end %016llx %llu device %llu mismatches %zu", static_cast<unsigned long long>(g_trace.sum),
        static_cast<unsigned long long>(g_trace.events), static_cast<unsigned long long>(end.sum), static_cast<unsigned long long>(end.events),
        static_cast<unsigned long long>(reached), g_mismatches.size());
    if (g_late) std::printf(" changed during the bind %d", g_changedDuringBind);
    std::printf("\n");
    for (const auto& line : g_mismatches) std::printf("  %s", line.c_str());
    return g_mismatches.empty() ? 0 : 2;
}

// What must hold in single draws. The tracker before this patch misses the last two, the difference in time: it looked for
// the second base before the bind, so it knew one given during the bind in the next draw only, and off the main thread
// also that of a material nobody had set up.
int Scenes(bool render) {
    World world;
    world.Begin(4);
    auto& tracker = D3D9TextureTracker::Instance();
    if (!tracker.Initialize(reinterpret_cast<IDirect3DDevice9Ex*>(&g_device))) Fail("the tracker did not start");
    const auto make = [&](const char* name, int shader) {
        auto* material = g_materialPool.New(g_names.Symbol(name), g_names.Symbol("Model textures"), shader);
        material->base = world.NewTexture(std::string(name) + "_a", 1);
        material->base2 = world.NewTexture(std::string(name) + "_b", 1);
        for (auto* texture : {material->base, material->base2}) texture->frames[0]->hashAfter = 0;
        world.all.push_back(material);
        return material;
    };
    // The tracker keeps what it finds on the second stage under a name of its own.
    const auto held = [&](const Material* material) {
        const std::string name = material->GetName();
        return tracker.GetTextureVariantCount(name.c_str()) + tracker.GetTextureVariantCount((name + "_stage1").c_str());
    };
    const auto draw = [&](Material* material, bool bound = true) {
        const Material* from = material->page ? material->page : material;
        if (bound) Bind(&g_context, material, material);
        else g_context.current = material;  // bound where the tracker does not see it
        Set(0, from->base->Current());
        Set(1, from->base2->Current());
    };
    const auto expect = [&](const char* scene, const Material* material, std::size_t count) {
        if (held(material) == count) return;
        std::printf("scene '%s' on the %s thread: %zu textures held, not %zu\n", scene, render ? "render" : "main", held(material), count);
        ++g_changedDuringBind;
    };

    auto* wall = make("world/wall", 3);
    wall->Precache();
    draw(wall);
    expect("a material's two textures", wall, 2);

    // A part of a material page is set up itself, but its list is the page's. The tracker knows the part; then the page
    // gets another second base and is unloaded before that one is set. On the main thread FindVar loads the page again;
    // on another there is no list, and nothing is known until the engine loads it.
    auto* sheet = make("world/sheet", 3);
    auto* part = make("world/sheet_part", 3);
    part->page = sheet;
    sheet->Precache();
    part->Precache();
    draw(part);
    expect("a part of a page", part, 2);
    sheet->Uncache();
    sheet->base2 = world.NewTexture("world/sheet_c", 1);
    sheet->base2->frames[0]->hashAfter = 0;
    Bind(&g_context, part, part);
    Set(0, sheet->base->Current());
    sheet->Uncache();
    Set(1, sheet->base2->Current());
    expect("a page unloaded under its part", part, render ? 2 : 3);
    sheet->Precache();
    draw(part);
    expect("the page is there again", part, 3);

    // Lua gives the material its second base while the material is being bound.
    g_late = true;
    auto* blend = make("nature/blend_given", 3);
    blend->proxy = 2;
    blend->Precache();
    blend->Give("$basetexture2", nullptr);
    draw(blend);
    expect("a second base given during the bind", blend, 2);
    // A material nobody has set up yet: the bind does.
    auto* fresh = make("world/fresh", 3);
    draw(fresh);
    expect("a material set up by its bind", fresh, 2);
    g_late = false;

    tracker.ClearCache();
    world.End();
    const int failed = g_changedDuringBind;
    if (!failed) std::printf("PASS scenes on the %s thread\n", render ? "render" : "main");
    return failed ? 3 : 0;
}

// What the tracker adds to a draw: a bind, the base texture and a lightmap, over a view of 3,000 draws.
int Bench() {
    g_random.state = 5;
    World world;
    world.Begin(8);
    for (auto* material : world.all) material->Uncache();
    world.all.clear();
    std::vector<Material*> view;
    for (int i = 0; i < 600; ++i) {
        auto* material = g_materialPool.New(g_names.Symbol("models/bench" + std::to_string(i)), g_names.Symbol("Model textures"), i % 3);
        material->base = world.NewTexture("textures/bench" + std::to_string(i), 1);
        for (auto* frame : material->base->frames) frame->hashAfter = 0;
        for (int k = 0; k < 3; ++k) material->extras.push_back("$more" + std::to_string(k));
        material->Precache();
        world.all.push_back(material);
        for (int k = 0; k < 5; ++k) view.push_back(material);
    }
    for (std::size_t i = view.size(); i > 1; --i) std::swap(view[i - 1], view[static_cast<std::size_t>(g_random.Below(static_cast<int>(i)))]);
    const auto run = [&](bool hooked, bool lightmaps) {
        using Clock = std::chrono::steady_clock;
        double best = 1e18;
        for (int round = 0; round < 60; ++round) {
            const auto start = Clock::now();
            for (auto* material : view) {
                Bind(&g_context, &material->queued, material);
                Set(0, material->base->Current());
                if (lightmaps) Set(1, world.lightmaps[0]);
            }
            const double took = std::chrono::duration<double, std::nano>(Clock::now() - start).count() / static_cast<double>(view.size());
            if (round >= 20 || !hooked) best = took < best ? took : best;
        }
        return best;
    };
    const double without = run(false, false), withoutBoth = run(false, true);
    auto& tracker = D3D9TextureTracker::Instance();
    if (!tracker.Initialize(reinterpret_cast<IDirect3DDevice9Ex*>(&g_device))) Fail("the tracker did not start");
    const double with = run(true, false), withBoth = run(true, true);
    std::printf("bench: the tracker adds %.1f ns to a draw, %.1f ns with a texture on the second stage too\n",
        with - without, withBoth - withoutBoth);
    tracker.Shutdown();
    return 0;
}

} // namespace

int main(int count, char** arguments) {
    std::uint64_t seed = 1;
    int draws = 60000;
    bool render = false, check = false, bench = false, scenes = false;
    for (int i = 1; i < count; ++i) {
        const std::string argument = arguments[i];
        if (argument == "--seed" && i + 1 < count) seed = std::strtoull(arguments[++i], nullptr, 10);
        else if (argument == "--draws" && i + 1 < count) draws = std::atoi(arguments[++i]);
        else if (argument == "--log" && i + 1 < count) g_trace.log = std::fopen(arguments[++i], "wb");
        else if (argument == "--render") render = true;
        else if (argument == "--late") g_late = true;
        else if (argument == "--check") check = true;
        else if (argument == "--bench") bench = true;
        else if (argument == "--scenes") scenes = true;
        else Fail(("unknown argument " + argument).c_str());
    }
    // The game's main thread opened the module; here it is this one, or one that is gone.
    if (render) std::thread([] { RenderThreadVars::RecordMainThread(); }).join();
    else RenderThreadVars::RecordMainThread();
    const int result = bench ? Bench() : scenes ? Scenes(render) : Play(seed, draws, check);
    if (g_trace.log) std::fclose(g_trace.log);
    return result;
}
