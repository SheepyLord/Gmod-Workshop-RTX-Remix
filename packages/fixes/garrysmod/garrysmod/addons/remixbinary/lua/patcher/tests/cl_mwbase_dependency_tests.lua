if not CLIENT then return end

RTXPatcher = nil
include("patcher/sh_core.lua")
include("patcher/cl_intercepts.lua")

local oldMW_ATTS = MW_ATTS
local oldMwUtils = mw_utils
local oldWeapons = weapons
local oldScriptedEnts = scripted_ents
local oldCreateClientConVar = CreateClientConVar
local oldGetConVar = GetConVar
local storedConVars = {}

local function createFakeConVar(default)
    return {
        GetBool = function() return tostring(default) ~= "0" end,
        GetString = function() return tostring(default) end,
        GetFloat = function() return tonumber(default) or 0 end,
        GetInt = function() return tonumber(default) or 0 end,
    }
end

CreateClientConVar = function(name, default)
    if storedConVars[name] then
        return storedConVars[name]
    end

    local convar = createFakeConVar(default)
    storedConVars[name] = convar
    return convar
end

GetConVar = function(name)
    return storedConVars[name]
end

-- MW Base's loader copies a class's inherited functions into it: the fake reflex sight shares the base's function, the
-- fake custom sight has its own.
local baseStencil = function() return "base" end
MW_ATTS = {
    att_sight_reticle = {
        Base = "att_sight",
        DoReticleStencil = baseStencil
    },
    att_fake_reflex = {
        Base = "att_sight_reticle",
        DoReticleStencil = baseStencil
    },
    att_fake_custom = {
        Base = "att_sight_reticle",
        DoReticleStencil = function() return "custom" end
    }
}

mw_utils = {
    IsAttachmentBasedOn = function(current, base)
        return current == base or (current == "att_fake_reflex" and base == "att_sight_reticle")
    end
}

weapons = {
    GetStored = function(className)
        if className == "mg_base" then return { ClassName = "mg_base" } end
        return nil
    end
}

scripted_ents = {
    GetStored = function(className)
        if className == "mg_viewmodel" then
            return {
                t = {
                    Draw = function() return "draw" end,
                    ViewBlur = function() return "blur" end
                }
            }
        end
        return nil
    end,
    Get = function() return nil end
}

local ok, err = pcall(function()
    include("patcher/addons/cl_mwbase.lua")

    local patch = RTXPatcher.Patches.mwbase
    if not patch then
        error("MWBase patch did not register")
    end

    local ready, context = patch.depends()
    if not ready then
        error("MWBase fake dependency did not resolve")
    end

    if not context.viewmodel or type(context.viewmodel.Draw) ~= "function" then
        error("MWBase viewmodel context missing Draw")
    end

    if not RTXPatcher.State.applied.mwbase then
        error("MWBase patch did not apply against fake dependencies")
    end

    if MW_ATTS.att_sight_reticle.DoReticleStencil == baseStencil then
        error("base reticle attachment was not wrapped")
    end

    if MW_ATTS.att_fake_reflex.DoReticleStencil == baseStencil then
        error("inherited reticle attachment was not wrapped")
    end

    if MW_ATTS.att_fake_custom.DoReticleStencil() ~= "custom" then
        error("an attachment's own DoReticleStencil was changed")
    end

    if MW_ATTS.att_sight_reticle.DoReticleStencil() ~= "base" then
        error("base reticle wrapper did not call original in fallback mode")
    end

    if MW_ATTS.att_fake_reflex.DoReticleStencil() ~= "base" then
        error("inherited reticle wrapper did not call original in fallback mode")
    end

    local wrappedCustomizationDraw = false
    local wrappedCustomizationBlur = false
    for _, state in pairs(RTXPatcher.State.functionIntercepts) do
        if state.id == "customization_draw" then wrappedCustomizationDraw = true end
        if state.id == "customization_blur" then wrappedCustomizationBlur = true end
    end

    if not wrappedCustomizationDraw then error("customization draw was not intercepted") end
    if not wrappedCustomizationBlur then error("customization blur was not intercepted") end

    if not RTXPatcher.State.mwbase or RTXPatcher.State.mwbase.sights ~= "after the path-traced image" then
        error("MWBase mode summary was not recorded")
    end
end)

MW_ATTS = oldMW_ATTS
mw_utils = oldMwUtils
weapons = oldWeapons
scripted_ents = oldScriptedEnts
CreateClientConVar = oldCreateClientConVar
GetConVar = oldGetConVar

if not ok then
    error(err, 0)
end

print("[RTXPatcherTests] PASS")
