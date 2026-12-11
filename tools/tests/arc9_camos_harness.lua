-- Runs the RTX fixes' ARC9 camo patch (packages/fixes/.../remixbinary/lua/patcher/addons/cl_arc9_camos.lua, ADR 0387)
-- under LuaJIT with a mocked patcher, GMod's matproxy module, materials whose passes are fixed when they are computed,
-- and stand-ins for ARC9's camo proxies and the RTX fixes' detail remover. Usage: luajit <this> <cl_arc9_camos.lua>
-- <scenario>. See the adjacent .md.
local source, scenario = ...

local convars = { rtx_patcher_arc9 = "1", rtx_patcher_arc9_camos = "1" }
local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end

CLIENT = true
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function CreateClientConVar(name, default)
    return { GetBool = function() return (convars[name] or default) ~= "0" end,
             GetString = function() return convars[name] or default end }
end
util = { TableToJSON = function() return "{}" end }
local commands = {}
concommand = { Add = function(name, fn) commands[name] = fn end }

local registered
RTXPatcher = {
    State = {},
    RegisterPatch = function(spec) registered = spec end,
    InterceptFunction = function(tbl, key, spec)
        local original = tbl[key]
        tbl[key] = function(...)
            local results = { original(...) }
            if spec.after then spec.after(results, ...) end
            return unpack(results)
        end
        return true
    end,
}

-- GMod's matproxy module as far as the patch depends on it (lua/includes/modules/matproxy.lua): Add keeps a template
-- and makes the materials' proxies anew from it when it is added again; Init copies the template for a material;
-- the engine calls Call at every bind.
local function copy(t) local out = {} for k, v in pairs(t) do out[k] = v end return out end
matproxy = { ProxyList = {}, ActiveList = {} }
function matproxy.Init(name, uname, mat, values)
    local template = matproxy.ProxyList[name]
    if not template then return end
    local proxy = copy(template)
    matproxy.ActiveList[uname] = proxy
    if proxy.init then proxy:init(mat, values) end
    proxy.Values, proxy.Material = values, mat
end
function matproxy.Add(tbl)
    local reloading = matproxy.ProxyList[tbl.name] ~= nil
    matproxy.ProxyList[tbl.name] = tbl
    if reloading then
        for uname, proxy in pairs(matproxy.ActiveList) do
            if proxy.name == tbl.name then matproxy.Init(tbl.name, uname, proxy.Material, proxy.Values) end
        end
    end
end
function matproxy.Call(uname, mat, ent)
    local proxy = matproxy.ActiveList[uname]
    if proxy and proxy.bind then proxy:bind(mat, ent) end
end

-- A material of Source's fixed-function VertexLitGeneric_DX7: its passes are fixed when it is computed (the detail
-- pass only if $detail was set then), and a draw makes the detail pass whenever $detail is set at the draw. That pass,
-- in ARC9's zero-alpha holosight draw after the path-traced image, is the aimed sight's flat black or white, whether the
-- material was computed with $detail or without it. GetTexture answers the error texture, not nil, for an undefined
-- texture variable, as GMod does.
local errorTexture = { IsError = function() return true end, GetName = function() return "error" end }
local function texture(name) return { IsError = function() return false end, GetName = function() return name end } end
local function material(name)
    local m = { name = name, vars = { ["$detailblendfactor"] = 0.4 }, computedWithDetail = false, recomputes = 0 }
    function m:GetTexture(var) return self.vars[var] or errorTexture end
    function m:SetTexture(var, value) self.vars[var] = texture(value) end
    function m:SetUndefined(var) self.vars[var] = nil end
    function m:GetFloat(var) return self.vars[var] end
    function m:SetFloat(var, value) self.vars[var] = value end
    function m:Recompute()
        self.recomputes = self.recomputes + 1
        self.computedWithDetail = self.vars["$detail"] ~= nil
    end
    function m:Draw()
        if self.vars["$detail"] == nil then return "plain" end
        return self.computedWithDetail and "detail pass" or "detail pass, computed without it"
    end
    return m
end

-- ARC9's camo proxies (arc9/client/cl_matproxy.lua), as they behave: CustomCamo sets the camo's texture whenever the
-- part has one and recomputes only when it takes a camo away again; Arc9CustomCamoAdvanced does the same with the
-- weapon's advanced camo. Arc9EnvMapTint stands for ARC9's other proxies.
local function addArc9Proxies()
    matproxy.Add({
        name = "CustomCamo",
        init = function(self, mat, values) self.DetailResult = values.camotexture end,
        bind = function(self, mat, ent)
            self.binds = (self.binds or 0) + 1
            if ent.fail then error("ARC9 failed", 0) end
            if self.DetailResult and ent.CustomCamoTexture then
                mat:SetTexture(self.DetailResult, ent.CustomCamoTexture)
                self.ShouldRecomputeIfSet = true
            elseif self.DetailResult then
                mat:SetUndefined(self.DetailResult)
                if self.ShouldRecomputeIfSet then mat:Recompute() self.ShouldRecomputeIfSet = false end
            end
        end,
    })
    matproxy.Add({
        name = "Arc9CustomCamoAdvanced",
        init = function(self, mat, values) self.DetailResult = values.camotexture or "" end,
        bind = function(self, mat, ent)
            if ent.advanced and self.DetailResult ~= "" then
                mat:SetTexture(self.DetailResult, ent.advanced)
                self.ShouldRecomputeIfSet = true
            elseif self.DetailResult ~= "" then
                mat:SetUndefined(self.DetailResult)
                if self.ShouldRecomputeIfSet then mat:Recompute() self.ShouldRecomputeIfSet = false end
            end
        end,
    })
    matproxy.Add({ name = "Arc9EnvMapTint", bind = function(self, mat) mat:SetFloat("$envmaptint", 0.2) end })
end

-- The RTX fixes' detail remover (cl_remove_detail_textures.lua): once per material, $detail undefined and recomputed.
local function removeDetail(mat) mat:SetUndefined("$detail") mat:Recompute() end

local camos = dofile(source)
assert(istable(camos) and isfunction(camos.WrapAll), "the patch module")
local function apply()
    local ready, reason = registered.depends()
    assert(ready, "ready: " .. tostring(reason))
    assert(registered.enabled(), "enabled")
    registered.apply()
end
local DESERT = "models/weapons/arc9/camo/arc9_flatcamo/vtf/flat_deserttan"
-- A camo material as GSR's Barska has it ($detail <- camoTexture), loaded and bound once without a camo, then
-- processed by the detail remover, as the view model pass does in an RTX session.
local function barska(uname, proxyName)
    local mat = material(uname)
    matproxy.Init(proxyName or "CustomCamo", uname, mat, { camotexture = "$detail" })
    matproxy.Call(uname, mat, {})
    mat:Recompute()
    removeDetail(mat)
    return mat
end
local function bindDraw(uname, mat, ent) matproxy.Call(uname, mat, ent) return mat:Draw() end

if scenario == "bug" then
    -- The fault this patch is for, with the guard off: the proxy sets $detail at every bind, after the detail remover
    -- computed the material without it and after a recompute with it alike.
    convars.rtx_patcher_arc9_camos = "0"
    addArc9Proxies()
    apply()
    local mat = barska("barska")
    local part = { CustomCamoTexture = DESERT }
    eq(bindDraw("barska", mat, part), "detail pass, computed without it", "ARC9 alone")
    eq(bindDraw("barska", mat, part), "detail pass, computed without it", "every frame")
    mat:Recompute()
    eq(bindDraw("barska", mat, part), "detail pass", "computed with it")
elseif scenario == "guard" then
    addArc9Proxies()
    apply()
    local mat = barska("barska")
    local before, binds = mat.recomputes, matproxy.ActiveList.barska.binds
    local part = { CustomCamoTexture = DESERT }
    for frame = 1, 3 do eq(bindDraw("barska", mat, part), "plain", "frame " .. frame) end
    eq(mat.vars["$detail"], nil, "$detail undefined after the bind")
    eq(mat.recomputes - before, 1, "computed again once, the first time a camo was set")
    eq(matproxy.ActiveList.barska.binds - binds, 3, "ARC9's bind ran once a bind")
    -- The camo taken away: ARC9's own path, which recomputes as it always did; still plain.
    eq(bindDraw("barska", mat, {}), "plain", "camo taken away")
    -- Other variables ARC9 sets are left alone.
    eq(mat.vars["$detailblendfactor"], 0.4, "the blend factor")
elseif scenario == "computed-with-camo" then
    -- A material computed while $detail held the camo (its first draw, or a recompute meanwhile): the first guarded
    -- bind computes it again without $detail.
    addArc9Proxies()
    local mat = material("eotech")
    matproxy.Init("CustomCamo", "eotech", mat, { camotexture = "$detail" })
    local part = { CustomCamoTexture = DESERT }
    matproxy.Call("eotech", mat, part)
    mat:Recompute()
    eq(mat.computedWithDetail, true, "set-up")
    apply()
    eq(bindDraw("eotech", mat, part), "plain", "the first guarded draw")
    eq(mat.computedWithDetail, false, "computed without $detail")
elseif scenario == "advanced" then
    addArc9Proxies()
    apply()
    local mat = barska("akbody", "Arc9CustomCamoAdvanced")
    eq(bindDraw("akbody", mat, { advanced = DESERT }), "plain", "advanced camo")
    eq(mat.vars["$detail"], nil)
    -- A material whose advanced proxy names no variable is left alone.
    local plain = material("plain")
    plain.vars["$detail"] = texture("its own")
    plain.computedWithDetail = true
    matproxy.Init("Arc9CustomCamoAdvanced", "plain", plain, {})
    eq(bindDraw("plain", plain, { advanced = DESERT }), "detail pass", "no camo variable")
    eq(plain.recomputes, 0)
elseif scenario == "templates" then
    -- A material loaded after the patch: GMod copies the wrapped template, which is not wrapped again.
    addArc9Proxies()
    apply()
    local wrappedBefore = camos.stats.wrapped
    local mat = barska("kobra")
    eq(camos.WrapAll(), 0, "nothing new to wrap")
    eq(camos.stats.wrapped, wrappedBefore, "no proxy wrapped twice")
    local part = { CustomCamoTexture = DESERT }
    local binds = matproxy.ActiveList.kobra.binds
    eq(bindDraw("kobra", mat, part), "plain")
    eq(matproxy.ActiveList.kobra.binds - binds, 1, "ARC9's bind ran once")
    eq(matproxy.ProxyList.Arc9EnvMapTint.bind ~= nil, true)
elseif scenario == "reload" then
    -- ARC9's Lua reloaded: it adds its proxies again and GMod makes the materials' proxies anew from them.
    addArc9Proxies()
    apply()
    local mat = barska("barska")
    addArc9Proxies()
    local part = { CustomCamoTexture = DESERT }
    eq(bindDraw("barska", mat, part), "plain", "after the reload")
    local later = barska("later")
    eq(bindDraw("later", later, part), "plain", "a material loaded after the reload")
elseif scenario == "switch" then
    -- Off: ARC9's proxies as they are. On again: each material is computed again once more.
    addArc9Proxies()
    apply()
    local mat = barska("barska")
    local part = { CustomCamoTexture = DESERT }
    eq(bindDraw("barska", mat, part), "plain")
    convars.rtx_patcher_arc9_camos = "0"
    eq(bindDraw("barska", mat, part), "detail pass, computed without it", "off")
    mat:Recompute() -- computed with the camo meanwhile
    convars.rtx_patcher_arc9_camos = "1"
    local before = mat.recomputes
    eq(bindDraw("barska", mat, part), "plain", "on again")
    eq(mat.recomputes - before, 1, "computed again once")
    eq(bindDraw("barska", mat, part), "plain")
    eq(mat.recomputes - before, 1, "only once")
    convars.rtx_patcher_arc9 = "0"
    eq(registered.enabled(), false, "rtx_patcher_arc9 0 turns the patch off")
    eq(bindDraw("barska", mat, part), "detail pass, computed without it", "rtx_patcher_arc9 0 turns the guard off")
elseif scenario == "others" then
    -- ARC9's other proxies and other add-ons' proxies are not wrapped.
    addArc9Proxies()
    local otherBind = function() end
    matproxy.Add({ name = "SomeoneElsesProxy", bind = otherBind })
    local tint = matproxy.ProxyList.Arc9EnvMapTint.bind
    apply()
    eq(matproxy.ProxyList.Arc9EnvMapTint.bind, tint, "Arc9EnvMapTint")
    eq(matproxy.ProxyList.SomeoneElsesProxy.bind, otherBind, "another add-on's proxy")
    local mat = material("receiver")
    matproxy.Init("Arc9EnvMapTint", "receiver", mat, {})
    matproxy.Call("receiver", mat, {})
    eq(mat.vars["$envmaptint"], 0.2)
elseif scenario == "error" then
    -- ARC9's error goes on as it was; the guard does nothing after it.
    addArc9Proxies()
    apply()
    local mat = barska("barska")
    mat.vars["$detail"] = texture(DESERT)
    local ok, err = pcall(matproxy.Call, "barska", mat, { CustomCamoTexture = DESERT, fail = true })
    eq(ok, false)
    eq(err, "ARC9 failed", "ARC9's own message")
    eq(mat.vars["$detail"] ~= nil, true, "left as ARC9 left it")
elseif scenario == "not-ready" then
    -- Without ARC9 the patch waits (the patcher retries), wrapping nothing.
    local ready, reason = registered.depends()
    eq(ready, false)
    eq(reason, "ARC9's camo proxies missing")
    eq(camos.WrapAll(), 0)
    assert(isfunction(commands.rtx_patcher_arc9_camos_status), "the status command")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
