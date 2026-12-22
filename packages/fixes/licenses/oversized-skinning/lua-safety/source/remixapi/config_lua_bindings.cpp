#ifdef _WIN64
#include "remixapi.h"
#include "upscaling_state.h"
#include "../remix_option_policy.h"
#include <tier0/dbg.h>

using namespace GarrysMod::Lua;

namespace RemixAPI {

namespace {

// Every text from Lua goes through the option policy, the shortcuts' below too (the native loader's ADR 0454).
bool TextAllowed(const char* function, const char* key, const std::string& value) {
    std::string reason;
    if (RemixOptionPolicy::LuaMaySet(key, value, &reason)) return true;
    Warning("[RemixConfig] %s: refused (%s)\n", function, reason.c_str());
    return false;
}

} // namespace

// Lua function: RemixConfig.SetConfigVariable(key, value)
LUA_FUNCTION(RemixConfig_SetConfigVariable) {
    if (!LUA->IsType(1, Type::String)) {
        Warning("[RemixConfig] SetConfigVariable: Expected string for config key, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    if (!LUA->IsType(2, Type::String)) {
        Warning("[RemixConfig] SetConfigVariable: Expected string for config value, got %s\n", LUA->GetTypeName(LUA->GetType(2)));
        LUA->PushBool(false);
        return 1;
    }
    
    std::string key = LUA->GetString(1);
    std::string value = LUA->GetString(2);

    // R19 (the native loader's ADR 0112): any server's client Lua reaches this. It refused the options
    // naming a file or folder; the native loader's review of 2026-11-16 (finding 2) found the rest open:
    // captures written on every frame a key is held, the sky probe's size, the replacement switches, the
    // crash hotkeys, a texture path the upstream merge added. Lua now sets only the options the RTX
    // package's own Lua sets (remix_option_policy.h), with values that name no drive, root, network path
    // or parent folder; everything else stays with rtx.conf and the Remix menu.
    std::string reason;
    if (!RemixOptionPolicy::LuaMaySet(key, value, &reason)) {
        Warning("[RemixConfig] SetConfigVariable: '%.128s' refused (%s); set it in rtx.conf or the Remix menu\n",
                key.c_str(), reason.c_str());
        LUA->PushBool(false);
        return 1;
    }

    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = configManager.SetConfigVariable(key, value);
    
    if (!result) {
        Warning("[RemixConfig] SetConfigVariable: Failed to set '%.128s' = '%.256s' (check if key exists and value is valid)\n", 
                key.c_str(), value.c_str());
    }
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.GetConfigVariable(key)
LUA_FUNCTION(RemixConfig_GetConfigVariable) {
    if (!LUA->IsType(1, Type::String)) {
        Warning("[RemixConfig] GetConfigVariable: Expected string for config key, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushString("");
        return 1;
    }
    
    std::string key = LUA->GetString(1);
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    std::string value = configManager.GetConfigVariable(key);
    
    LUA->PushString(value.c_str());
    return 1;
}

// The export lookup also supports older SDK headers; no optional interface tail is dereferenced.
LUA_FUNCTION(RemixConfig_GetUpscalingState) {
    using Read = remixapi_ErrorCode(REMIXAPI_CALL*)(const char*, char*, uint32_t, uint32_t*);
    HMODULE runtime = GetModuleHandleW(L"d3d9.dll");
    auto read = runtime ? reinterpret_cast<Read>(GetProcAddress(runtime, "remixapi_GetGameValue")) : nullptr;
    UpscalingReadback::State state;
    if (!read || !UpscalingReadback::ReadState([read](const char* key, char* value, uint32_t size, uint32_t* actual) {
            return read(key, value, size, actual) == REMIXAPI_ERROR_CODE_SUCCESS;
        }, state)) {
        LUA->PushNil();
        return 1;
    }
    LUA->CreateTable();
    LUA->PushBool(state.ready); LUA->SetField(-2, "ready");
    LUA->PushNumber(state.upscaler); LUA->SetField(-2, "upscaler");
    LUA->PushNumber(state.frameGeneration); LUA->SetField(-2, "frame_generation");
    LUA->PushBool(state.dlss); LUA->SetField(-2, "dlss_supported");
    LUA->PushBool(state.dlfg); LUA->SetField(-2, "dlss_frame_generation_supported");
    LUA->PushBool(state.fsrfg); LUA->SetField(-2, "fsr_frame_generation_supported");
    return 1;
}

// Lua function: RemixConfig.GetUIState()
LUA_FUNCTION(RemixConfig_GetUIState) {
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    remix::UIState state = configManager.GetUIState();
    
    LUA->PushNumber(static_cast<double>(state));
    return 1;
}

// Lua function: RemixConfig.SetUIState(state)
LUA_FUNCTION(RemixConfig_SetUIState) {
    if (!LUA->IsType(1, Type::Number)) {
        Warning("[RemixConfig] SetUIState: Expected number for UI state, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    int stateNum = static_cast<int>(LUA->GetNumber(1));
    remix::UIState state = static_cast<remix::UIState>(stateNum);
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = configManager.SetUIState(state);
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetAdvancedUI(enabled)
LUA_FUNCTION(RemixConfig_SetAdvancedUI) {
    if (!LUA->IsType(1, Type::Bool)) {
        Warning("[RemixConfig] SetAdvancedUI: Expected boolean for advanced UI enabled, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    bool enabled = LUA->GetBool(1);
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = configManager.SetConfigVariable("rtx.defaultToAdvancedUI", enabled ? "True" : "False");
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetRaytracing(enabled)
LUA_FUNCTION(RemixConfig_SetRaytracing) {
    if (!LUA->IsType(1, Type::Bool)) {
        Warning("[RemixConfig] SetRaytracing: Expected boolean for raytracing state, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    bool enabled = LUA->GetBool(1);
    std::string value = enabled ? "1" : "0";
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = configManager.SetConfigVariable("rtx.enableRaytracing", value);
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetIgnoreDirectionalLights(enabled)
LUA_FUNCTION(RemixConfig_SetIgnoreDirectionalLights) {
    if (!LUA->IsType(1, Type::Bool)) {
        Warning("[RemixConfig] SetIgnoreDirectionalLights: Expected boolean for ignore directional lights state, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    bool enabled = LUA->GetBool(1);
    std::string value = enabled ? "1" : "0";
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = configManager.SetConfigVariable("rtx.ignoreGameDirectionalLights", value);
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetUpscaler(upscaler)
LUA_FUNCTION(RemixConfig_SetUpscaler) {
    if (!LUA->IsType(1, Type::String)) {
        Warning("[RemixConfig] SetUpscaler: Expected string for upscaler type, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    std::string upscaler = LUA->GetString(1);
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = TextAllowed("SetUpscaler", "rtx.upscaler", upscaler) &&
                  configManager.SetConfigVariable("rtx.upscaler", upscaler);
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetDenoiser(denoiser)
LUA_FUNCTION(RemixConfig_SetDenoiser) {
    if (!LUA->IsType(1, Type::String)) {
        Warning("[RemixConfig] SetDenoiser: Expected string for denoiser type, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    std::string denoiser = LUA->GetString(1);
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = TextAllowed("SetDenoiser", "rtx.denoiser", denoiser) &&
                  configManager.SetConfigVariable("rtx.denoiser", denoiser);
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetReflectionUpscaler(upscaler)
LUA_FUNCTION(RemixConfig_SetReflectionUpscaler) {
    if (!LUA->IsType(1, Type::String)) {
        Warning("[RemixConfig] SetReflectionUpscaler: Expected string for reflection upscaler type, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    std::string upscaler = LUA->GetString(1);
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = TextAllowed("SetReflectionUpscaler", "rtx.reflectionUpscaler", upscaler) &&
                  configManager.SetConfigVariable("rtx.reflectionUpscaler", upscaler);
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetRenderResolutionScale(scale)
LUA_FUNCTION(RemixConfig_SetRenderResolutionScale) {
    if (!LUA->IsType(1, Type::Number)) {
        Warning("[RemixConfig] SetRenderResolutionScale: Expected number for render resolution scale, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    float scale = static_cast<float>(LUA->GetNumber(1));
    std::string value = std::to_string(scale);
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = configManager.SetConfigVariable("rtx.renderResolutionScale", value);
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetMaxBounces(bounces)
LUA_FUNCTION(RemixConfig_SetMaxBounces) {
    if (!LUA->IsType(1, Type::Number)) {
        Warning("[RemixConfig] SetMaxBounces: Expected number for max bounces, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    int bounces = static_cast<int>(LUA->GetNumber(1));
    std::string value = std::to_string(bounces);
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = configManager.SetConfigVariable("rtx.maxBounces", value);
    
    LUA->PushBool(result);
    return 1;
}

// Lua function: RemixConfig.SetVolumetricEnabled(enabled)
LUA_FUNCTION(RemixConfig_SetVolumetricEnabled) {
    if (!LUA->IsType(1, Type::Bool)) {
        Warning("[RemixConfig] SetVolumetricEnabled: Expected boolean for volumetric enabled state, got %s\n", LUA->GetTypeName(LUA->GetType(1)));
        LUA->PushBool(false);
        return 1;
    }
    
    bool enabled = LUA->GetBool(1);
    std::string value = enabled ? "1" : "0";
    
    auto& configManager = RemixAPI::Instance().GetConfigManager();
    bool result = configManager.SetConfigVariable("rtx.volumetricEnabled", value);
    
    LUA->PushBool(result);
    return 1;
}


// Initialize Configuration Manager Lua bindings
void ConfigManager::InitializeLuaBindings() {
    if (!m_lua) return;
    
    // Get the global table
    m_lua->PushSpecial(GarrysMod::Lua::SPECIAL_GLOB);
    
    // Create RemixConfig table
    m_lua->CreateTable();
    
    // Core configuration functions
    m_lua->PushCFunction(RemixConfig_SetConfigVariable);
    m_lua->SetField(-2, "SetConfigVariable");
    
    m_lua->PushCFunction(RemixConfig_GetUpscalingState);
    m_lua->SetField(-2, "GetUpscalingState");

    m_lua->PushCFunction(RemixConfig_GetConfigVariable);
    m_lua->SetField(-2, "GetConfigVariable");
    
    // UI state functions
    m_lua->PushCFunction(RemixConfig_GetUIState);
    m_lua->SetField(-2, "GetUIState");
    
    m_lua->PushCFunction(RemixConfig_SetUIState);
    m_lua->SetField(-2, "SetUIState");
    
    m_lua->PushCFunction(RemixConfig_SetAdvancedUI);
    m_lua->SetField(-2, "SetAdvancedUI");
    
    // Common configuration shortcuts
    m_lua->PushCFunction(RemixConfig_SetRaytracing);
    m_lua->SetField(-2, "SetRaytracing");
    
    m_lua->PushCFunction(RemixConfig_SetIgnoreDirectionalLights);
    m_lua->SetField(-2, "SetIgnoreDirectionalLights");
    
    m_lua->PushCFunction(RemixConfig_SetUpscaler);
    m_lua->SetField(-2, "SetUpscaler");
    
    m_lua->PushCFunction(RemixConfig_SetDenoiser);
    m_lua->SetField(-2, "SetDenoiser");
    
    m_lua->PushCFunction(RemixConfig_SetReflectionUpscaler);
    m_lua->SetField(-2, "SetReflectionUpscaler");
    
    m_lua->PushCFunction(RemixConfig_SetRenderResolutionScale);
    m_lua->SetField(-2, "SetRenderResolutionScale");
    
    m_lua->PushCFunction(RemixConfig_SetMaxBounces);
    m_lua->SetField(-2, "SetMaxBounces");
    
    m_lua->PushCFunction(RemixConfig_SetVolumetricEnabled);
    m_lua->SetField(-2, "SetVolumetricEnabled");
    
    // Add UI state constants
    m_lua->CreateTable();
    m_lua->PushNumber(static_cast<double>(remix::UIState::None));
    m_lua->SetField(-2, "None");
    m_lua->PushNumber(static_cast<double>(remix::UIState::Basic));
    m_lua->SetField(-2, "Basic");
    m_lua->PushNumber(static_cast<double>(remix::UIState::Advanced));
    m_lua->SetField(-2, "Advanced");
    m_lua->SetField(-2, "UIState");
    
    // Set the table as a global field
    m_lua->SetField(-2, "RemixConfig");
    
    // Pop the global table
    m_lua->Pop();
    
    Msg("[ConfigManager] Lua bindings initialized\n");
}

} // namespace RemixAPI

#endif // _WIN64 