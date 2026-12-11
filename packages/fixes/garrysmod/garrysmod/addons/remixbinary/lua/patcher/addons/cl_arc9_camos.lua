if not CLIENT then return end
if not RTXPatcher then return end

-- ARC9's camos under RTX Remix (the native-loader project, ADR 0387).
--
-- ARC9 puts a camo on a gun and its parts through two material proxies of its own (CustomCamo and
-- Arc9CustomCamoAdvanced, arc9/client/cl_matproxy.lua): each time a part that carries a camo is bound, the proxy sets the
-- material's $detail to the camo's texture, and it recomputes the material only when it takes the camo away again. RTX
-- sessions draw models with Source's fixed-function shaders (VertexLitGeneric_DX7), where $detail is an extra pass that
-- multiplies what is already drawn. ARC9 draws a holosight's body a second time with zero alpha to mark where its
-- reticle goes, and in RTX sessions that draw comes after the path-traced image (cl_arc9.lua, 5.): with a camo's
-- $detail set, it put flat black over an aimed red dot's body (GSR's Barska and EOTech with ARC9's Desert Tan) or flat
-- white (its Kobra), whether the material had been computed with $detail or without it.
--
-- In RTX sessions the variable such a proxy sets is undefined again right after it binds, so the material draws as it
-- does when the camo is taken off; the first time a bind left a camo there, the material is computed again, in case it
-- was computed while the camo was set. RTX Remix never showed the camo (a part looks the same with it and without it in
-- the path-traced image); without RTX this file does not run. rtx_patcher_arc9_camos 0 (or rtx_patcher_arc9 0) leaves
-- ARC9's proxies as they are.
local Patcher = RTXPatcher

local function createClientConVar(name, default, help)
    if CreateClientConVar then
        local convar = CreateClientConVar(name, default, true, false, help)
        if convar then return convar end
    end
    if GetConVar then
        local convar = GetConVar(name)
        if convar then return convar end
    end
    return { GetBool = function() return tostring(default) ~= "0" end }
end

local cvEnabled = createClientConVar("rtx_patcher_arc9", "1", "Enable ARC9 RTX Remix compatibility patches")
local cvCamos = createClientConVar("rtx_patcher_arc9_camos", "1",
    "Keep ARC9 camos' detail textures off in RTX sessions (RTX Remix cannot show them; with them an aimed sight drew black)")

Patcher.ARC9Camos = Patcher.ARC9Camos or {}
local Camos = Patcher.ARC9Camos

-- ARC9's camo proxies; each keeps the name of the variable it sets to the camo's texture in DetailResult.
Camos.PROXIES = { CustomCamo = true, Arc9CustomCamoAdvanced = true }
Camos.stats = Camos.stats or { wrapped = 0, recomputed = 0 }
local stats = Camos.stats

-- Raised whenever the guard is switched on again, so each material is computed again once.
local generation = 1
local guarding = nil
local function on()
    local now = cvEnabled:GetBool() and cvCamos:GetBool()
    if now ~= guarding then
        if now then generation = generation + 1 end
        guarding = now
    end
    return now
end
Camos.On = on

-- The bind functions of this file, so a proxy is never wrapped twice (an instance GMod copies from a wrapped template
-- keeps its wrapper).
local wrappers = setmetatable({}, { __mode = "k" })

-- After ARC9's bind the variable is undefined, whatever it holds (GetTexture answers the error texture, not nil, for an
-- undefined texture variable). The first time a bind left a camo's texture there, the material is computed again.
local function guarded(original)
    local function bind(self, mat, ent, ...)
        original(self, mat, ent, ...)
        if not on() then return end
        local var = self.DetailResult
        if not isstring(var) or var == "" or not mat then return end
        local recompute = false
        if self.NLCamoGeneration ~= generation then
            local texture = mat:GetTexture(var)
            recompute = texture ~= nil and not texture:IsError()
        end
        mat:SetUndefined(var)
        if recompute then
            self.NLCamoGeneration = generation
            mat:Recompute()
            stats.recomputed = stats.recomputed + 1
        end
    end
    wrappers[bind] = true
    return bind
end

local function wrap(proxy)
    if not istable(proxy) or not isfunction(proxy.bind) or wrappers[proxy.bind] then return false end
    proxy.bind = guarded(proxy.bind)
    stats.wrapped = stats.wrapped + 1
    return true
end

-- The templates (matproxy.Init copies them for every material that names them) and the proxies already made.
function Camos.WrapAll()
    if not istable(matproxy) then return 0 end
    local count = 0
    if istable(matproxy.ProxyList) then
        for name in pairs(Camos.PROXIES) do
            if wrap(matproxy.ProxyList[name]) then count = count + 1 end
        end
    end
    if istable(matproxy.ActiveList) then
        for _, proxy in pairs(matproxy.ActiveList) do
            if istable(proxy) and Camos.PROXIES[proxy.name] and wrap(proxy) then count = count + 1 end
        end
    end
    return count
end

function Camos.IsReady()
    if not istable(matproxy) or not istable(matproxy.ProxyList) then return false, "matproxy missing" end
    for name in pairs(Camos.PROXIES) do
        if matproxy.ProxyList[name] then return true end
    end
    return false, "ARC9's camo proxies missing"
end

if concommand and concommand.Add then concommand.Add("rtx_patcher_arc9_camos_status", function()
    print("[RTXPatcher] ARC9 camos " .. util.TableToJSON({ on = on(), wrapped = stats.wrapped, recomputed = stats.recomputed }))
end) end

Patcher.RegisterPatch({
    id = "arc9_camos",
    label = "ARC9 camos",
    side = "client",
    enabled = function() return cvEnabled:GetBool() end,
    depends = Camos.IsReady,
    apply = function()
        Camos.WrapAll()
        -- ARC9 adds its proxies again when its Lua is reloaded: GMod then makes the materials' proxies anew from them.
        if isfunction(matproxy.Add) then
            Patcher.InterceptFunction(matproxy, "Add", {
                patchId = "arc9_camos",
                id = "matproxy_add",
                after = function(_, tbl)
                    if istable(tbl) and Camos.PROXIES[tbl.name] then Camos.WrapAll() end
                end
            })
        end
        Patcher.State.arc9_camos = { detail = "kept off in RTX sessions (rtx_patcher_arc9_camos)" }
    end,
    retryInterval = 1,
    maxAttempts = 120
})

return Camos
