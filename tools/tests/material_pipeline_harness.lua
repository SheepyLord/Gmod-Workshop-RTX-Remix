-- The RTX fixes' material pipeline and the entities that appear while a map runs (cl_material_pipeline.lua): a fixer costs
-- a fifth of a millisecond on a clock of its own.
-- usage: luajit material_pipeline_harness.lua <cl_material_pipeline.lua>
local function check(ok, why) if not ok then error("FAIL " .. why, 2) end end
local clock, timers, hooks, fixed, order, idle = 0, {}, {}, {}, {}, false
CLIENT = true
jit = {arch = "x64"}
function SysTime() return clock end
function Color() return {} end
function MsgC() end
function print() end
function IsValid(v) return type(v) == "table" and v.valid ~= false end
function LocalPlayer() end
function CreateClientConVar() end
function GetConVar() return {GetBool = function() return false end} end
concommand = {Add = function() end}
hook = {Add = function(event, id, fn) hooks[event .. "/" .. id] = fn end, Remove = function(event, id) hooks[event .. "/" .. id] = nil end}
timer = {Simple = function(delay, fn) timers[#timers + 1] = {at = clock + delay, fn = fn} end}
ents = {GetAll = function() return {} end}
game = {GetWorld = function() end}
table.Count = function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local off = {IsEnabled = function() return false end}
RTXFixPBR, RTXFixRefract, RTXRemoveDetail = off, off, off
RTXFixSolidColor = {IsEnabled = function() return true end, ProcessMaterial = function(name)
    if not idle then idle = true clock = clock + .015 end
    fixed[name] = (fixed[name] or 0) + 1 order[#order + 1] = name clock = clock + .0002
end}
assert(loadfile(arg[1]))()

-- One frame: the timers that are due, and what they cost.
local longest = 0
local function frame()
    local due, rest = {}, {}
    for _, t in ipairs(timers) do if t.at <= clock then due[#due + 1] = t.fn else rest[#rest + 1] = t end end
    timers = rest
    local before = clock
    for _, fn in ipairs(due) do fn() end
    check(clock == before, "work in the middle of a frame")
    -- The first question to the game at a frame's end waits for its render thread, as the game itself would do next.
    idle = false
    if hooks["PostRender/RTXMaterialPipeline_NewEntity"] then hooks["PostRender/RTXMaterialPipeline_NewEntity"]() end
    local cost = clock - before - (idle and .015 or 0)
    longest = math.max(longest, cost)
    clock = clock + .016
    return cost
end
for _ = 1, 40 do frame() end -- the pipeline starts half a second after the player is in
hooks["InitPostEntity/RTXMaterialPipeline_Init"]()
for _ = 1, 40 do frame() end
local appear = hooks["OnEntityCreated/RTXMaterialPipeline_NewEntity"]
local function entity(names, over)
    return {GetMaterials = function() return names end, GetSubMaterial = function(_, i) return over and over[i] or "" end}
end
local function run() local frames, quiet = 0, 0 while #timers > 0 or quiet < 2 do if frame() > 0 then frames, quiet = frames + 1, 0 else quiet = quiet + 1 end check(clock < 100, "it never ends") end return frames end

-- A prop: all of it in the frame in which it was done before.
appear(entity({"a", "b", "c"}))
local frames = run()
check(frames == 1 and fixed.a == 1 and fixed.b == 1 and fixed.c == 1, "a prop's materials in one frame: " .. frames)
-- A character of a hundred materials, and one of its kind in the middle of it.
local many = {} for i = 1, 100 do many[i] = "mmd/x/" .. i end
order, longest = {}, 0
appear(entity(many, {[3] = "over"}))
for _ = 1, 9 do frame() end
appear(entity(many))
run()
check(longest < .0013, "a frame of " .. longest * 1000 .. " ms")
check(#order == 101 and fixed.over == 1, #order .. " materials")
for i = 1, 100 do check(fixed["mmd/x/" .. i] == 1, "material " .. i .. " was done " .. tostring(fixed["mmd/x/" .. i]) .. " times") end
-- One that goes before its turn asks for nothing, and what was done is not done again.
local gone = entity({"d"}) appear(gone) gone.valid = false run() check(not fixed.d, "an entity that is gone")
appear(entity(many)) check(run() == 0, "done again")
-- After a map's clean-up everything is new, as before.
hooks["PostCleanupMap/RTXMaterialPipeline_Reinit"]() run()
appear(entity({"a"})) run() check(fixed.a == 2, "after a clean-up")
io.write("PASS\n")
