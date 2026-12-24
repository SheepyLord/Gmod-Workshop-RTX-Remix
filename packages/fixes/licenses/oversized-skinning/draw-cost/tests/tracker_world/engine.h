// The engine as the texture tracker sees it, for tests that run the tracker's own source without the game: materials
// whose parameters can be taken away and built again at the same addresses, textures, the render context, the renderer's
// API and the console. Only what d3d9_texture_tracker.cpp calls is here. The headers under sdk/ lead here.
#pragma once

#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <d3d9.h>

#include <cstdarg>
#include <cstdint>
#include <string>
#include <vector>

// The tracker prints a mismatch of its self-check once a second. Here every look at the clock is seconds later, so none
// hides behind another.
unsigned long long TestTicks();
#define GetTickCount64 TestTicks

#define TEXTURE_GROUP_VGUI "VGUI textures"
#define TEXTURE_GROUP_OTHER "Other textures"

class ITexture {
public:
    virtual const char* GetName() const = 0;
    virtual bool IsError() const = 0;
    virtual int GetActualWidth() const = 0;
    virtual int GetActualHeight() const = 0;
    virtual void IncrementReferenceCount() = 0;
    virtual void DecrementReferenceCount() = 0;
};

class IMaterialVar {
public:
    virtual ITexture* GetTextureValue() = 0;
    virtual const char* GetName() const = 0;
    virtual unsigned short GetNameAsSymbol() const = 0;
};

class IMaterial {
public:
    virtual const char* GetName() const = 0;
    virtual const char* GetTextureGroupName() const = 0;
    virtual bool InMaterialPage() = 0;
    virtual IMaterial* GetMaterialPage() = 0;
    virtual IMaterialVar* FindVar(const char* name, bool* found, bool complain = true) = 0;
    virtual IMaterialVar* FindVarFast(const char* name, unsigned* token) = 0;
    virtual void IncrementReferenceCount() = 0;
    virtual void DecrementReferenceCount() = 0;
    virtual int ShaderParamCount() const = 0;
    virtual IMaterialVar** GetShaderParams() = 0;
    virtual bool IsErrorMaterial() const = 0;
    virtual const char* GetShaderName() const = 0;
    virtual bool IsPrecached() const = 0;
};

class IMatRenderContext {
public:
    virtual void Slot0() {}
    virtual void Slot1() {}
    virtual void Slot2() {}
    virtual void Slot3() {}
    virtual void Slot4() {}
    virtual void Slot5() {}
    virtual void Slot6() {}
    virtual void Bind(IMaterial* material, void* proxy) = 0;  // the slot the tracker takes over
    virtual IMaterial* GetCurrentMaterial() = 0;
};

class IShader {
public:
    virtual const char* GetName() const = 0;
    virtual int GetNumParams() const = 0;
    virtual const char* GetParamName(int parameter) const = 0;
};

class IMaterialSystem {
public:
    virtual int GetShaders(int first, int most, IShader** list) const = 0;
    virtual IMatRenderContext* GetRenderContext() = 0;
    virtual IMaterial* FindMaterial(const char* name, const char* group, bool complain) = 0;
    virtual bool IsMaterialLoaded(const char* name) = 0;
};

// The console: two variables and one command, what bind_console_controls.h asks for.
constexpr int FCVAR_NONE = 0, FCVAR_ARCHIVE = 0x80;
class CCommand {};
class ConCommandBase {
public:
    virtual ~ConCommandBase() = default;
    const char* GetName() const { return name.c_str(); }
    bool IsFlagSet(int) const { return false; }
    void RemoveFlags(int) {}
    std::string name;
};
class IConVar {
public:
    virtual const char* GetName() const = 0;
};
class ConVar : public ConCommandBase {
public:
    bool GetBool() const { return value; }
    bool value = false;
};
class ConCommand : public ConCommandBase {
public:
    ConCommand(const char* command, void (*call)(const CCommand&), const char*) : run(call) { name = command; }
    void (*run)(const CCommand&);
};
class ICvar {
public:
    using Changed = void (*)(IConVar*, const char*, float);
    ConVar cache, check;
    Changed changed = nullptr;
    ICvar() {
        cache.name = "rtx_texture_bind_cache";
        cache.value = true;
        check.name = "rtx_texture_bind_cache_check";
    }
    void InstallGlobalChangeCallback(Changed callback) { changed = callback; }
    void RemoveGlobalChangeCallback(Changed) { changed = nullptr; }
    ConVar* FindVar(const char* wanted) { return cache.name == wanted ? &cache : check.name == wanted ? &check : nullptr; }
    ConCommandBase* FindCommandBase(const char* wanted) {
        if (command && command->name == wanted) return command;
        return FindVar(wanted);
    }
    ConCommand* FindCommand(const char* wanted) { return command && command->name == wanted ? command : nullptr; }
    void RegisterConCommand(ConCommandBase* added) { command = static_cast<ConCommand*>(added); }
    void UnregisterConCommand(ConCommandBase*) { command = nullptr; }
    ConCommand* command = nullptr;
};
namespace GarrysMod { namespace Lua {
class ILuaBase;
class ILuaConVars {
public:
    ConVar* CreateConVar(const char*, const char*, const char*, int) { return nullptr; }
};
}}
#define GMOD_LUACONVARS_INTERFACE "LUACONVARS001"
namespace SourceSDK {
class FactoryLoader {
public:
    explicit FactoryLoader(const char*) {}
    template<class T> T* GetInterface(const char*) { return nullptr; }
};
}

using FileHandle_t = void*;
class IFileSystem {
public:
    FileHandle_t Open(const char*, const char*, const char*) { return nullptr; }
    int Size(FileHandle_t) { return 0; }
    void Close(FileHandle_t) {}
    int Read(void*, int, FileHandle_t) { return 0; }
};

// What the tracker prints is not compared: only a line that names a mismatch of the self-check is kept.
void Msg(const char* format, ...);
void Warning(const char* format, ...);

namespace remix {
template<class T> class Result {
public:
    Result(T answer) : held(answer), good(true) {}
    explicit operator bool() const { return good; }
    T value() const { return held; }

private:
    T held;
    bool good;
};
class Interface {
public:
    Result<std::uint64_t> dxvk_GetTextureHash(IDirect3DTexture9* texture);
    void AddTextureHash(const char* list, const char* hash);
    void RemoveTextureHash(const char* list, const char* hash);
};
}

// The rest of the module: what the tracker tells it is the trace two builds are compared by.
namespace MaterialPipeline {
class Pipeline {
public:
    static void OnNewMaterialDetected(const std::string& name, std::uint64_t hash, IDirect3DTexture9* texture);
};
}
