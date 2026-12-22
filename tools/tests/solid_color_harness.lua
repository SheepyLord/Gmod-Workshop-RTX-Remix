-- The RTX fixes' check for textures of a single colour, with a stand-in for the module that counts whole files read.
-- usage: luajit solid_color_harness.lua <cl_fix_solid_color_materials.lua>
CLIENT = true
jit = jit or {}
jit.arch = "x64"
FCVAR_ARCHIVE, RT_SIZE_LITERAL, MATERIAL_RT_DEPTH_NONE, IMAGE_FORMAT_RGBA8888 = 128, 9, 2, 0
bit = require("bit")
local function noop() end
function Color(...) return {...} end
MsgC = noop
function CreateConVar(_, value) return {GetBool = function() return value ~= "0" end} end
concommand, hook, cvars, timer = {Add = noop}, {Add = noop}, {AddChangeCallback = noop}, {Simple = noop}
surface, cam = {SetDrawColor = noop, DrawRect = noop}, {Start2D = noop, End2D = noop}
render = {PushRenderTarget = noop, PopRenderTarget = noop, Clear = noop}
function GetRenderTargetEx(name, w, h) return {name = name, w = w, h = h} end
-- Files as the module sees them: width, height, and the colour if it is one.
local files = {
    ["mmd/t/atlas"] = {4096, 4096}, ["mmd/t/tall"] = {256, 1024}, ["mmd/t/wide"] = {1024, 64}, ["props/edge"] = {512, 512},
    ["props/white"] = {16, 16, {255, 255, 255, 255}}, ["props/red"] = {512, 512, {200, 0, 0, 255}}, ["props/small"] = {128, 64},
    ["props/picmip"] = {1024, 1024},
}
local read, fixed = {}, {}
HashCollisionFixer = {
    CheckSolidColor = function(name)
        local f = files[name]
        read[#read + 1] = name
        if not f or f[1] > 512 or f[2] > 512 then return false end -- as the module: after reading the file
        if not f[3] then return false, 0, 0, 0, 0, f[1], f[2] end
        return true, f[3][1], f[3][2], f[3][3], f[3][4], f[1], f[2]
    end,
    InvalidateMaterialCache = function() return 1 end,
    MarkMaterialFixed = function(name) fixed[#fixed + 1] = name end,
}
local broken = {}
local scale = {["props/picmip"] = 4} -- a lower texture quality: loaded at a quarter of its size
function Material(name)
    local texture = name:gsub("^material/", "")
    local mat = {}
    function mat:IsError() return broken[name] == true end
    function mat:GetString() return texture end
    function mat:SetTexture(_, value) mat.replaced = value end
    function mat:GetTexture()
        if name == "material/_rt_none" then return nil end
        local f, by = files[texture], scale[texture] or 1
        return {IsError = function() return f == nil end, Width = function() return f and f[1] / by or 32 end,
            Height = function() return f and f[2] / by or 32 end}
    end
    return mat
end
dofile(arg[1])
local function ask(texture)
    read = {}
    return RTXFixSolidColor.ProcessMaterial("material/" .. texture), #read
end
local function check(texture, solid, files_read)
    local is, n = ask(texture)
    assert(is == solid and n == files_read, texture .. ": " .. tostring(is) .. " after reading " .. n .. " files")
end
-- Too large for the check: answered without the file.
check("mmd/t/atlas", false, 0) check("mmd/t/tall", false, 0) check("mmd/t/wide", false, 0)
-- Everything the check looks at is still looked at, up to the very edge.
check("props/edge", false, 1) check("props/small", false, 1) check("props/white", true, 1) check("props/red", true, 1)
assert(#fixed == 2)
-- A texture that was loaded smaller than its file, one that is not there and one that is no file go the old way.
check("props/picmip", false, 1) check("props/missing", false, 1) check("_rt_none", false, 1)
-- Asked again, nobody reads anything.
for _, name in ipairs({"mmd/t/atlas", "props/white", "props/edge"}) do
    local _, n = ask(name) assert(n == 0, name .. " was read again")
end
print("PASS solid colours: 3 files of 10 not read")
