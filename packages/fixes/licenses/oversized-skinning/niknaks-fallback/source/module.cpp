// Hardware skinning patches - enable to force HW skinning and bone export for RTX Remix
#define HWSKIN_PATCHES

#define DELAYIMP_INSECURE_WRITABLE_HOOKS
#ifdef _WIN32
#pragma comment(linker, "/DELAYLOAD:\"tier0.dll\"")
#include <Windows.h>
#include <DelayImp.h>
#endif

#include "GarrysMod/Lua/Interface.h"
#include "cdll_client_int.h"
#include "materialsystem/imaterialsystem.h"
#include <shaderapi/ishaderapi.h>
#include "e_utils.h"
#include <Windows.h>
#include <d3d9.h>
#include "GarrysMod/FactoryLoader.hpp"

// Only include Remix API headers in 64-bit builds
#ifdef _WIN64
#include <remix/remix.h>
#include <remix/remix_c.h>
#include "remixapi/remixapi.h"
#include "advmat_rtx_bridge/bridge.h"
#include "advmat_rtx_bridge/lua_bindings.h"
#include "d3d9_texture_tracker.h"
#include "patch_manager.h"
#include "culling_patches.h"
#include "startup_lua_bindings.h"
#include "map_reader_lua.h"
#endif // _WIN64

#include "prop_fixes.h" 
#include "HardwareSkinningHooks.h" 
#include <culling_fixes.h>
#include <modelload_fixes.h>
#include <globalconvars.h>
#include "model_draw_hook.h"
#include "material_pipeline/material_pipeline.h"
#ifdef _WIN64
#include "cleanup_drain.h"
#include "engine_line.h"
#include "live_vtable.h"
#include "game_root.h"
#include "model_reload_policy.h"
#include "render_thread_vars.h"
#include <filesystem>
#include <optional>
#include <string>
#endif

#ifdef GMOD_MAIN
extern IMaterialSystem* materials = NULL;
#endif

#ifdef _WIN64
// Global pointers for Remix and Source Engine interfaces
extern IMaterialSystem* materials;
extern IMaterialSystem* materials;
remix::Interface* g_remix = nullptr;
IDirect3DDevice9Ex* g_d3dDevice = nullptr;

// Remix API present auto-instancing callback
typedef remixapi_ErrorCode (REMIXAPI_CALL* PFN_remixapi_AutoInstancePersistentLights)(void);
static PFN_remixapi_AutoInstancePersistentLights g_pfnAutoInstancePersistentLights = nullptr;
static void __stdcall RemixPresentCallback() {
    if (g_pfnAutoInstancePersistentLights) {
        g_pfnAutoInstancePersistentLights();
    }
}

namespace {
    ConCommand* g_flushTexturesCommand = nullptr;
    ConCommand* g_vramStatsCommand = nullptr;
    ICvar* g_commandCvar = nullptr;
    bool g_moduleClosing = false;
    bool g_engineLineAccepted = false;

    void* RegisteredInterface(HMODULE provider, const char* version) {
        if (!provider) return nullptr;
        const auto factory = reinterpret_cast<CreateInterfaceFn>(GetProcAddress(provider, "CreateInterface"));
        return factory ? factory(version, nullptr) : nullptr;
    }

    // Only factory lookup and inspection of its result are safe before the
    // line is known. No virtual method is called through the candidate table.
    IMaterialSystem* CheckEngineLine() {
        if (!RegisteredInterface(GetModuleHandleW(L"vstdlib.dll"), CVAR_INTERFACE_VERSION))
            return nullptr;
        const HMODULE provider = GetModuleHandleW(L"materialsystem.dll");
        auto* system = static_cast<IMaterialSystem*>(RegisteredInterface(provider, MATERIAL_SYSTEM_INTERFACE_VERSION));
        return LiveVTable::HasLength<EngineLine::MaterialSystemSlots>(provider, system) ? system : nullptr;
    }

    void PrintVramStats() {
        remixapi_VramStats stats = {};
        if (!RemixAPI::RemixAPI::Instance().GetResourceManager().GetVramStats(stats)) {
            Warning("[RTX Texture Cleanup] Unable to read Remix VRAM stats\n");
            return;
        }

        constexpr double bytesPerMiB = 1024.0 * 1024.0;
        Msg("[RTX VRAM] driver %.1f / %.1f MiB, DXVK allocated %.1f MiB, used %.1f MiB, retained %.1f MiB\n",
            stats.driverAllocatedBytes / bytesPerMiB,
            stats.driverBudgetBytes / bytesPerMiB,
            stats.totalAllocatedBytes / bytesPerMiB,
            stats.totalUsedBytes / bytesPerMiB,
            stats.poolRetainedBytes / bytesPerMiB);
        Msg("[RTX VRAM] replacement textures %.1f MiB, geometry %.1f MiB, buffers %.1f MiB, AS %.1f MiB, OMM %.1f MiB, render targets %.1f MiB, texture cache %u\n",
            stats.usedMaterialTextureBytes / bytesPerMiB,
            stats.usedReplacementGeometryBytes / bytesPerMiB,
            stats.usedBufferBytes / bytesPerMiB,
            stats.usedAccelerationStructureBytes / bytesPerMiB,
            stats.usedOpacityMicromapBytes / bytesPerMiB,
            stats.usedRenderTargetBytes / bytesPerMiB,
            stats.forkTextureCacheCount);
        Msg("[RTX VRAM] D3D9 app textures %.1f MiB, D3D9 app buffers %.1f MiB\n",
            stats.usedAppTextureBytes / bytesPerMiB,
            stats.usedAppBufferBytes / bytesPerMiB);
    }

    // The native loader's ADR 0262: runs the render calls this thread has queued, through the engine guard's exported
    // flush (cleanup_drain.h). Both copies of the engine guard (gmcl_ and gmsv_) can be in the process; only the one
    // that installed its queue check answers. Throws nothing.
    CleanupDrain::Result DrainQueuedRenderCalls() noexcept {
        try {
            const bool singleThreaded = materials && materials->GetThreadMode() == MATERIAL_SINGLE_THREADED;
            CleanupDrain::QueueFlush copies[CleanupDrain::kCopies] = {};
            const wchar_t* const names[CleanupDrain::kCopies] = {
                L"gmcl_nlengineguard_win64.dll", L"gmsv_nlengineguard_win64.dll"};
            if (!singleThreaded) {
                for (std::size_t i = 0; i < CleanupDrain::kCopies; ++i) {
                    const HMODULE module = GetModuleHandleW(names[i]);
                    if (module) {
                        copies[i] = reinterpret_cast<CleanupDrain::QueueFlush>(
                            GetProcAddress(module, CleanupDrain::kExport));
                    }
                }
            }
            return CleanupDrain::Decide(singleThreaded, copies, CleanupDrain::kCopies);
        } catch (...) {
            CleanupDrain::Result refused;
            CleanupDrain::SetReason(refused, "the queue flush failed");
            return refused;
        }
    }

    bool PerformTextureCleanup(const char* reason, bool honorMapExitConvar) {
        if (g_moduleClosing) {
            return false;
        }
        if (honorMapExitConvar
            && GlobalConvars::rtx_flush_textures_on_map_exit
            && !GlobalConvars::rtx_flush_textures_on_map_exit->GetBool()) {
            Msg("[RTX Texture Cleanup] Skipping map-exit purge because rtx_flush_textures_on_map_exit is disabled\n");
            return false;
        }

        // The native loader's ADR 0262: UncacheAllMaterials below destroys every file-based material's variables,
        // while setters the main thread queued in queued rendering still hold them (the render thread, or
        // AllowThreading(false), would run them on freed memory). Whoever calls the cleanup (the map-exit hook, the
        // Lua global, rtx_flush_textures), the engine guard runs those queued calls first, or the purge is skipped.
        const CleanupDrain::Result drain = DrainQueuedRenderCalls();
        if (!drain.mayRun) {
            Msg("[RTX Texture Cleanup] Purge skipped: queued render calls could not be run first (%s)\n", drain.why);
            return false;
        }
        if (drain.calls > 0) {
            Msg("[RTX Texture Cleanup] Ran %llu queued render calls before the purge\n",
                static_cast<unsigned long long>(drain.calls));
        }

        Msg("[RTX Texture Cleanup] Starting cleanup (%s)\n", reason);
        Msg("[RTX Texture Cleanup] VRAM before Source material purge:\n");
        PrintVramStats();

        // IMaterialSystem::Flush flushes only this thread's render context; it does not run the calls the main
        // thread has recorded in queued rendering (those ran above, through the engine guard: ADR 0262).
        if (materials) {
            materials->Flush(true);
        }

        // Release pipeline-owned D3D9 references before asking Source to discard
        // every cached material and its texture references. Materials are lazily
        // precached again when Source binds them in the next map.
        MaterialPipeline::Pipeline::Instance().ClearMapState();
        if (materials) {
            materials->UncacheAllMaterials();
            Msg("[RTX Texture Cleanup] Source material cache fully uncached\n");
        } else {
            Warning("[RTX Texture Cleanup] Material system is unavailable; Source texture cleanup was skipped\n");
        }

        const bool requested = RemixAPI::RemixAPI::Instance().GetResourceManager().ForceCleanup();
        if (requested) {
            Msg("[RTX Texture Cleanup] Renderer purge queued for the next render-thread tick\n");
        }
        return requested;
    }

    void FlushTexturesCommand(const CCommand&) {
        PerformTextureCleanup("manual console command", false);
    }

    void VramStatsCommand(const CCommand&) {
        PrintVramStats();
    }

    void RegisterTextureCleanupCommands() {
        g_commandCvar = cvar;
        if (!g_commandCvar) {
            static SourceSDK::FactoryLoader vstdlibLoader("vstdlib");
            g_commandCvar = vstdlibLoader.GetInterface<ICvar>(CVAR_INTERFACE_VERSION);
        }
        if (!g_commandCvar) {
            Warning("[RTX Texture Cleanup] Failed to resolve %s; console commands were not registered\n",
                CVAR_INTERFACE_VERSION);
            return;
        }

        D3D9TextureTracker::RegisterBindControls(g_commandCvar);
        if (!g_commandCvar->FindCommand("rtx_flush_textures")) {
            g_flushTexturesCommand = new ConCommand(
                "rtx_flush_textures", FlushTexturesCommand,
                "Fully uncache Source materials and purge texture VRAM; textures reload lazily and may hitch");
            g_commandCvar->RegisterConCommand(g_flushTexturesCommand);
        }
        if (!g_commandCvar->FindCommand("rtx_vram_stats")) {
            g_vramStatsCommand = new ConCommand(
                "rtx_vram_stats", VramStatsCommand,
                "Print RTX Remix VRAM usage by category");
            g_commandCvar->RegisterConCommand(g_vramStatsCommand);
        }
        Msg("[RTX Texture Cleanup] Console commands registered through %s\n",
            CVAR_INTERFACE_VERSION);
    }

    void UnregisterTextureCleanupCommands() {
        D3D9TextureTracker::UnregisterBindControls();
        if (g_commandCvar && g_flushTexturesCommand) {
            g_commandCvar->UnregisterConCommand(g_flushTexturesCommand);
            delete g_flushTexturesCommand;
            g_flushTexturesCommand = nullptr;
        }
        if (g_commandCvar && g_vramStatsCommand) {
            g_commandCvar->UnregisterConCommand(g_vramStatsCommand);
            delete g_vramStatsCommand;
            g_vramStatsCommand = nullptr;
        }
        g_commandCvar = nullptr;
    }

    // Undo the parts of GMOD_MODULE_OPEN that already ran before it reports a
    // failure: the tracker's vtable hooks would otherwise keep pointing into this
    // module across a retried require or after the DLL is unloaded.
    void RollBackFailedOpen() {
        D3D9TextureTracker::Instance().Shutdown();
        if (g_remix) {
            delete g_remix;
            g_remix = nullptr;
        }
        g_d3dDevice = nullptr;
    }

}

#endif

using namespace GarrysMod::Lua;

// Define a proper LOG_GENERAL replacement function
void DummyLogGeneral(const char* prefix, const char* msg, ...) {
    // Basic implementation
    char buffer[1024];
    va_list args;
    va_start(args, msg);
    vsprintf_s(buffer, sizeof(buffer), msg, args);
    va_end(args);
    Msg("[LOG_GENERAL] %s: %s\n", prefix, buffer);
}

// In your delay load hook:
FARPROC WINAPI MyDelayLoadHook(unsigned dliNotify, PDelayLoadInfo pdli)
{
    if (dliNotify == dliFailGetProc) {
        if (strcmp(pdli->dlp.szProcName, "LOG_GENERAL") == 0) {
            // Return our function instead of a dummy variable
            return (FARPROC)DummyLogGeneral;
        }
    }
    return NULL;
}

// Define the hook variable
__declspec(selectany) PfnDliHook __pfnDliNotifyHook2 = MyDelayLoadHook;

// Lua function implementations for static lighting control
LUA_FUNCTION(SetForceStaticLighting_Lua) {
    try {
        Msg("[gmRTX - Binary Module] SetForceStaticLighting_Lua called\n");
        
        if (!LUA->IsType(1, GarrysMod::Lua::Type::Bool)) {
            LUA->ThrowError("Expected boolean argument for SetForceStaticLighting");
            return 0;
        }
        
        bool enable = LUA->GetBool(1);
        Msg("[gmRTX - Binary Module] Setting force static lighting to: %s\n", enable ? "true" : "false");
        
        // Use the SetForceStaticLighting function which will update both the global var and ConVar
        SetForceStaticLighting(enable);
        return 0;
    }
    catch (...) {
        Error("[gmRTX - Binary Module] Exception in SetForceStaticLighting\n");
        return 0;
    }
}

LUA_FUNCTION(GetForceStaticLighting_Lua) {
    try {
        Msg("[gmRTX - Binary Module] GetForceStaticLighting_Lua called\n");
        
        // Use the GetForceStaticLighting function which checks ConVar first
        bool enabled = GetForceStaticLighting();
        Msg("[gmRTX - Binary Module] Current force static lighting state: %s\n", enabled ? "true" : "false");
        LUA->PushBool(enabled);
        return 1;
    }
    catch (...) {
        Error("[gmRTX - Binary Module] Exception in GetForceStaticLighting\n");
        LUA->PushBool(false);
        return 1;
    }
}

LUA_FUNCTION(SetModelDrawHookEnabled_Lua) {
    try {
        Msg("[gmRTX - Binary Module] SetModelDrawHookEnabled_Lua called\n");
        
        if (!LUA->IsType(1, GarrysMod::Lua::Type::Bool)) {
            LUA->ThrowError("Expected boolean argument for SetModelDrawHookEnabled");
            return 0;
        }
        
        bool enable = LUA->GetBool(1);
        Msg("[gmRTX - Binary Module] Setting model draw hook enabled to: %s\n", enable ? "true" : "false");
        SetModelDrawHookEnabled(enable);
        return 0;
    }
    catch (...) {
        Error("[gmRTX - Binary Module] Exception in SetModelDrawHookEnabled\n");
        return 0;
    }
}

#ifdef _WIN64
// The native loader's review of 2026-11-16 (finding 24): any Lua can call the reload, which discards the
// meshes studiorender draws; it runs only while the material system draws on this thread, and at most
// twice for one client Lua state (model_reload_policy.h). Returns whether it ran.
static ModelReloadPolicy::Allowance g_modelReloads;

LUA_FUNCTION(ReloadModelsAfterHardwareSkinningSettings_Lua) {
    try {
        const bool singleThreaded = materials && materials->GetThreadMode() == MATERIAL_SINGLE_THREADED;
        std::string reason;
        if (!g_modelReloads.Take(singleThreaded, &reason)) {
            Msg("[gmRTX - Model Load Fixes] Model reload skipped: %s\n", reason.c_str());
            LUA->PushBool(false);
            return 1;
        }
        ModelLoadHooks::Instance().ReloadModelsAfterSettings();
        LUA->PushBool(true);
        return 1;
    }
    catch (...) {
        Error("[gmRTX - Model Load Fixes] Exception while reloading models after hardware-skinning settings\n");
        return 0;
    }
}

LUA_FUNCTION(CleanupMapTextures_Lua) {
    try {
        LUA->PushBool(PerformTextureCleanup("client Lua ShutDown", true));
        return 1;
    }
    catch (...) {
        Error("[RTX Texture Cleanup] Exception in map-exit cleanup\n");
        LUA->PushBool(false);
        return 1;
    }
}
#endif

GMOD_MODULE_OPEN() {
    // Render-thread-vars: this is the game's main thread; material variable lookups elsewhere walk the parameters.
    RenderThreadVars::RecordMainThread();
#ifdef _WIN64
    auto* verifiedMaterials = CheckEngineLine();
    if (!verifiedMaterials) {
        LUA->ThrowError("RTXFixesBinary: engine line mismatch (" CVAR_INTERFACE_VERSION ", VMaterialSystem080)");
        return 0;
    }
    g_engineLineAccepted = true;
#endif
    try {
#ifdef _WIN64
        g_moduleClosing = false;
        g_modelReloads.Reset(); // a new client Lua state, one map (model_reload_policy.h)
#endif
        Msg("[gmRTX - Binary Module] - Module loaded!\n"); 

        // Remix initialization is only available in 64-bit builds for now
#ifdef _WIN64
        materials = verifiedMaterials;
        Msg("[gmRTX - Binary Module] Material system loaded: %s\n", MATERIAL_SYSTEM_INTERFACE_VERSION);
        if (!GameRoot::Get())
            Warning("[RTX Fixes 2] Cannot locate the game root from this module in garrysmod/lua/bin. "
                    "ToPBR, rtx.conf reads and the material editor writer are disabled.\n");

        // Find Source's D3D9 device
        auto sourceDevice = static_cast<IDirect3DDevice9Ex*>(FindD3D9Device());
        if (!sourceDevice) {
            LUA->ThrowError("[gmRTX - Binary Module] Failed to find D3D9 device");
            return 0;
        }
        
        // Store the device globally for RemixAPI use
        g_d3dDevice = sourceDevice;

        // Initialize D3D9 texture tracker
        if (!D3D9TextureTracker::Instance().Initialize(sourceDevice)) {
            Warning("[gmRTX - Binary Module] Failed to initialize D3D9 texture tracker\n");
        }

        // Initialize Remix
        if (auto interf = remix::lib::loadRemixDllAndInitialize(L"d3d9.dll")) {
            g_remix = new remix::Interface{ *interf };
        }
        else {
            RollBackFailedOpen();
            LUA->ThrowError("[gmRTX - Binary Module] - remix::loadRemixDllAndInitialize() failed");
            return 0;
        }

        g_remix->dxvk_RegisterD3D9Device(sourceDevice);

        // Initialize the new comprehensive RemixAPI
        if (!RemixAPI::RemixAPI::Instance().Initialize(g_remix, LUA)) {
            RollBackFailedOpen();
            LUA->ThrowError("[gmRTX - Binary Module] Failed to initialize RemixAPI");
            return 0;
        }

        // Prepared GMA materials need only the already loaded startup proxy's
        // status and scoped fallback API; no separate material-writer module.
        AstraStartup::RegisterLua(LUA);

        // The NikNaks fallback's map reader (ADR 0388): the RTX fixes' Lua reads maps through it when NikNaks is
        // not loaded.
        RTXMapReader::RegisterLua(LUA);

        // Register native Remix API frame callbacks to submit lights (resolve dynamically)
        {
            typedef remixapi_ErrorCode (REMIXAPI_CALL* PFN_remixapi_RegisterCallbacks)(
                PFN_remixapi_BridgeCallback,
                PFN_remixapi_BridgeCallback,
                PFN_remixapi_BridgeCallback);
            HMODULE hRemix = nullptr;
            if (g_remix && g_remix->m_RemixDLL) {
                hRemix = g_remix->m_RemixDLL;
            }
            if (!hRemix) {
                hRemix = GetModuleHandleA("d3d9.dll");
            }
            if (hRemix) {
                // Resolve optional auto-instancing helper
                g_pfnAutoInstancePersistentLights = reinterpret_cast<PFN_remixapi_AutoInstancePersistentLights>(
                    GetProcAddress(hRemix, "remixapi_AutoInstancePersistentLights"));
                auto pfnRegister = reinterpret_cast<PFN_remixapi_RegisterCallbacks>(
                    GetProcAddress(hRemix, "remixapi_RegisterCallbacks"));
                if (pfnRegister) {
                    // Use present callback to auto-instance all persistent external API lights each frame
                    // Disabled: rely on explicit per-frame submissions from RemixAPI::LightManager
                    PFN_remixapi_BridgeCallback presentCb = nullptr;
                    pfnRegister(nullptr, nullptr, presentCb);
                } else {
                    Msg("[gmRTX - Binary Module] remixapi_RegisterCallbacks not found in d3d9.dll, skipping callback registration.\n");
                }
            } else {
                Msg("[gmRTX - Binary Module] d3d9.dll not loaded yet, skipping callback registration.\n");
            }
        }

        // Configure RTX settings through the new API
        auto& configManager = RemixAPI::RemixAPI::Instance().GetConfigManager();
        configManager.SetConfigVariable("rtx.enableAdvancedMode", "1");
        configManager.SetConfigVariable("rtx.fallbackLightMode", "0");

        // Register and apply runtime culling patches
        InitCullingPatches();
        RegisterCullingPatchLuaFunctions(LUA);

        GlobalConvars::InitialiseConVars();
        RegisterTextureCleanupCommands();
#endif //_WIN64

#if defined(HWSKIN_PATCHES) && defined(_WIN64)
        HardwareSkinningHooks::Instance().Initialize();
#endif

        ModelRenderHooks::Instance().Initialize();
        ModelLoadHooks::Instance().Initialize();
        //ModelDrawHook::Instance().Initialize();

        // Register Lua functions
        LUA->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB); 

        // Static lighting control functions
        Msg("[gmRTX - Binary Module] Registering SetForceStaticLighting Lua function...\n");
        LUA->PushCFunction(SetForceStaticLighting_Lua);
        LUA->SetField(-2, "SetForceStaticLighting");

        Msg("[gmRTX - Binary Module] Registering GetForceStaticLighting Lua function...\n");
        LUA->PushCFunction(GetForceStaticLighting_Lua);
        LUA->SetField(-2, "GetForceStaticLighting");

#ifdef _WIN64
        Msg("[gmRTX - Binary Module] Registering RTX_CleanupMapTextures Lua function...\n");
        LUA->PushCFunction(CleanupMapTextures_Lua);
        LUA->SetField(-2, "RTX_CleanupMapTextures");

        Msg("[gmRTX - Binary Module] Registering RTX_ReloadModelsAfterHardwareSkinningSettings Lua function...\n");
        LUA->PushCFunction(ReloadModelsAfterHardwareSkinningSettings_Lua);
        LUA->SetField(-2, "RTX_ReloadModelsAfterHardwareSkinningSettings");
#endif

        //Msg("[gmRTX - Binary Module] Registering SetModelDrawHookEnabled Lua function...\n");
        //LUA->PushCFunction(SetModelDrawHookEnabled_Lua);
        //LUA->SetField(-2, "SetModelDrawHookEnabled");

        // Only register Remix-related Lua functions in 64-bit builds
        #ifdef _WIN64
            // The new RemixAPI is already initialized above, which initializes
            // the unified MaterialPipeline (including HashCollisionFixer)
            // No need for separate HashCollisionFixer initialization here
        #endif // _WIN64    

        LUA->Pop();

#ifdef _WIN64
        const auto& gameRoot = GameRoot::Get();
        if (gameRoot && !advmat::rtx_bridge::RegisterLua(LUA, *gameRoot)) {
            Warning("[AdvMat RTX Bridge] Failed to register Lua provider\n");
        }
#endif

        Msg("[gmRTX - Binary Module] Module initialization completed successfully!\n");
        return 0;
    }
    catch (...) {
#ifdef _WIN64
        UnregisterTextureCleanupCommands();
        GlobalConvars::RemoveFallbacks();
#endif
        Error("[gmRTX - Binary Module] Exception in module initialization\n");
        return 0;
    }
}

GMOD_MODULE_CLOSE() {
#ifdef _WIN64
    if (!g_engineLineAccepted) return 0;
    g_engineLineAccepted = false;
#endif
    try {
        Msg("[gmRTX - Binary Module] Shutting down module...\n");

#ifdef _WIN64
        g_moduleClosing = true;
        UnregisterTextureCleanupCommands();
        advmat::rtx_bridge::UnregisterLua(LUA);

        // Restore all runtime patches before shutdown
        ShutdownCullingPatches();
        PatchManager::Instance().RestoreAll();

        RemixAPI::RemixAPI::Instance().Shutdown();
        // The pipeline only removes the tracker if it finished initializing; the
        // hooks module open installed must go regardless.
        D3D9TextureTracker::Instance().Shutdown();
        g_d3dDevice = nullptr;
#endif // _WIN64

#if defined(HWSKIN_PATCHES) && defined(_WIN64)
        HardwareSkinningHooks::Instance().Shutdown();
#endif

       ModelRenderHooks::Instance().Shutdown();
       ModelLoadHooks::Instance().Shutdown();
       //ModelDrawHook::Instance().Shutdown();

#ifdef _WIN64
        GlobalConvars::RemoveFallbacks();
        if (g_remix) {
            delete g_remix;
            g_remix = nullptr;
        }
#endif

        Msg("[gmRTX - Binary Module] Module shutdown complete\n");
        return 0;
    }
    catch (...) {
        Error("[gmRTX - Binary Module] Exception in module shutdown\n");
        return 0;
    }
}
