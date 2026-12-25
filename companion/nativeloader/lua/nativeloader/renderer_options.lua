-- Options of the renderer that stand on a page of the game (rtx.gmod.*): the foam on the water, the bright edges of broken
-- glass, lit smoke. A page has a console variable for each effect; this file carries what they say over to Remix.
--
-- Remix has a menu of its own (Alt+X), and its Save Settings keeps whatever was set by then, by us as well. Two rules follow:
--   * What no page ever changed is not written. What somebody saved in Remix's menu stays theirs.
--   * What a page did change is written at each map's start from then on, at its default too. Otherwise foam that was off on our
--     page while somebody saved in Remix's menu would stay off in every later game, and our page would say that it is on.
-- Which ones these are stands in data/nativeloader_companion/renderer_options.txt, a name in each line.
--
-- include("nativeloader/renderer_options.lua") returns the module. Documented in renderer_options.lua.md beside this file.
if NATIVELOADER_RENDERER then return NATIVELOADER_RENDERER end

local FOLDER, FILE = "nativeloader_companion", "nativeloader_companion/renderer_options.txt"
local TIMER = "nativeloader_renderer_options"
local EVERY = 0.1          -- s between two rounds of writing while somebody drags a slider
local SOON, TRIES = 2, 15  -- s after a map's start, and how many times that long Remix may keep us waiting

local R = { parts = {}, order = {}, touched = {}, started = false }
NATIVELOADER_RENDERER = R

do
    local size = file.Size(FILE, "DATA") or -1
    if size > 0 and size < 8192 then
        for id in (file.Read(FILE, "DATA") or ""):gmatch("[%w_%.]+") do R.touched[id] = true end
    end
end

local function remember(id)
    if R.touched[id] then return end
    R.touched[id] = true
    local names = {}
    for name in pairs(R.touched) do names[#names + 1] = name end
    table.sort(names)
    file.CreateDir(FOLDER)
    file.Write(FILE, table.concat(names, "\n") .. "\n")
end

local function ready()
    return istable(RemixConfig) and isfunction(RemixConfig.SetConfigVariable)
end

-- What a part wants, as far as Remix does not have it from us already. One that Remix refused, because it is older than the
-- option, is not asked again: each refusal is a line in the console.
local function write(part)
    part.dirty = nil
    for option, text in pairs(part.options()) do
        if part.given[option] ~= text and part.known[option] ~= false then
            local ok, taken = pcall(RemixConfig.SetConfigVariable, option, text)
            part.known[option] = ok and taken ~= false
            if part.known[option] then part.given[option] = text end
        end
    end
end

local function writeAll()
    if not ready() then return end
    for _, id in ipairs(R.order) do
        local part = R.parts[id]
        if part.dirty then write(part) end
    end
end

local function changed(part)
    remember(part.id)
    part.dirty = true
    if R.started and not timer.Exists(TIMER) then timer.Create(TIMER, EVERY, 1, writeAll) end
end

-- At a map's start: what was changed on a page once, and what is not at its default whoever set it.
local function start(part)
    local own = R.touched[part.id]
    for _, c in ipairs(part.convars) do
        if math.abs((tonumber(c:GetString()) or 0) - (tonumber(c:GetDefault()) or 0)) > 1e-4 then own = true end
    end
    if own then changed(part) end
end

-- One effect: its name, the console variables it depends on (their objects), and what the renderer is to have, a function that
-- returns {["rtx.gmod.<option>"] = "<text>", ...}. Adding it again replaces it.
function R.Add(id, convars, options)
    local part = R.parts[id]
    if not part then
        part = { id = id, given = {}, known = {} }
        R.parts[id] = part
        R.order[#R.order + 1] = id
    end
    part.convars, part.options = convars, options
    for _, c in ipairs(convars) do
        cvars.AddChangeCallback(c:GetName(), function() changed(part) end, TIMER .. "." .. id)
    end
    if R.started then start(part) end
end

-- Whether the renderer has the option: true or false once it was asked, nil before.
function R.Known(id, option)
    local part = R.parts[id]
    if part then return part.known[option] end
end

hook.Add("InitPostEntity", TIMER, function()
    local tries = 0
    timer.Create(TIMER .. ".start", SOON, TRIES, function()
        tries = tries + 1
        if not ready() and tries < TRIES then return end
        timer.Remove(TIMER .. ".start")
        R.started = true
        for _, id in ipairs(R.order) do start(R.parts[id]) end
    end)
end)

return R
