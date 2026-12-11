-- Runs the companion's real nativeloader/menu/niknaks_note.lua in a mocked menu realm: the account's subscriptions
-- (engine.GetAddons, steamworks.IsSubscribed), the menu's hooks, timers on the mocked clock, whether a game runs or
-- loads, the PBR note's Shown, the screen, cookies, the companion's catalog, gui.OpenURL, Steam's overlay, the pointer
-- and Derma.
-- Usage: luajit <this> <repo> <scenario>. See the adjacent .md.
local root, scenario = ...
local SCRIPT = root .. "/companion/nativeloader/lua/nativeloader/menu/niknaks_note.lua"
local ITEM = "2861839844"
local URL = "https://steamcommunity.com/sharedfiles/filedetails/?id=" .. ITEM
local COOKIE = "nativeloader.niknaks-note"
local NAME = "NativeLoaderNikNaksNote"

local cookies, convars, logs, panels, hooks, commands = {}, { gmod_language = "en" }, {}, {}, {}, {}
local inGame, loading, now, width, height = false, false, 100, 1920, 1080
local viewed, opened = {}, {}
local addons, lookups = {}, 0 -- the account's subscriptions as the menu lists them; engine.GetAddons calls
local hovered -- the panel under the pointer
local failBuild = false
local timers = {} -- in creation order: { name, delay, left (0 = for ever), fn, at }

local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end

MENU_DLL = scenario ~= "not-menu" or nil
-- GMod's extensions that LuaJIT lacks.
function istable(v) return type(v) == "table" end
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function string.TrimRight(s) return (s:gsub("%s+$", "")) end
function string.TrimLeft(s) return (s:gsub("^%s+", "")) end
utf8 = {}
function utf8.char(code)
    if code < 0x80 then return string.char(code) end
    if code < 0x800 then return string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40) end
    return string.char(0xE0 + math.floor(code / 0x1000), 0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
end
function utf8.codes(s)
    local i = 1
    return function()
        if i > #s then return nil end
        local b, code, n = s:byte(i), 0, 1
        if b < 0x80 then code = b
        elseif b < 0xE0 then code, n = (b - 0xC0) * 0x40 + (s:byte(i + 1) - 0x80), 2
        else code, n = (b - 0xE0) * 0x1000 + (s:byte(i + 1) - 0x80) * 0x40 + (s:byte(i + 2) - 0x80), 3 end
        local at = i
        i = i + n
        return at, code
    end
end
function MsgN(text) logs[#logs + 1] = text end
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
function ScrW() return width end
function ScrH() return height end
function SysTime() return now end
function IsInGame() return inGame end
function IsInLoading() return loading end
function CompileString(source, name) return loadstring(source, name) end
function GetConVar(name)
    if convars[name] == nil then return nil end
    return { GetString = function() return convars[name] end }
end
cookie = {
    GetString = function(key, default) local v = cookies[key] if v == nil then return default end return v end,
    Set = function(key, value) cookies[key] = tostring(value) end,
}
file = { Read = function() return nil end }
engine = { GetAddons = function()
    lookups = lookups + 1
    return addons
end }
steamworks = { ViewFile = function(id) viewed[#viewed + 1] = id end }
gui = { OpenURL = function(url) opened[#opened + 1] = url end }
hook = { Add = function(event, name, fn) hooks[event .. "/" .. name] = fn end }
concommand = { Add = function(name, fn) commands[name] = fn end }
-- GMod's timers on the mocked clock: run by frame() before the Think hooks, each due one once a frame.
local function timerAt(name)
    for i, t in ipairs(timers) do if t.name == name then return i end end
end
timer = {
    Create = function(name, delay, reps, fn)
        local i = timerAt(name)
        if i then table.remove(timers, i) end
        timers[#timers + 1] = { name = name, delay = delay, left = reps, fn = fn, at = now + delay }
    end,
    Simple = function(delay, fn) timers[#timers + 1] = { delay = delay, left = 1, fn = fn, at = now + delay } end,
    Remove = function(name)
        local i = timerAt(name)
        if i then table.remove(timers, i) end
    end,
}
local function indexOf(t)
    for i, x in ipairs(timers) do if x == t then return i end end
end
local function runTimers()
    local due = {}
    for _, t in ipairs(timers) do if now >= t.at then due[#due + 1] = t end end
    for _, t in ipairs(due) do
        local i = indexOf(t)
        if i then -- an earlier callback may have removed or replaced it
            if t.left > 0 then
                t.left = t.left - 1
                if t.left == 0 then table.remove(timers, i) end
            end
            t.at = t.at + t.delay
            t.fn()
        end
    end
end
surface = {
    CreateFont = function() end, SetFont = function() end,
    GetTextSize = function(text) return #text * 9, 20 end,
    SetDrawColor = function() end, DrawRect = function() end,
}
local drawn = {}
draw = { RoundedBox = function() end, SimpleText = function(text) drawn[#drawn + 1] = text end }
function IsValid(v) return v ~= nil and v.removed ~= true end
local Panel = {}
Panel.__index = Panel
function Panel:SetSize(w, h) self.w, self.h = w, h end
function Panel:SetPos(x, y) self.x, self.y = x, y end
function Panel:SetWide(w) self.w = w end
function Panel:GetWide() return self.w or 0 end
function Panel:SetTall(h) self.h = h end
function Panel:GetTall() return self.h or 0 end
function Panel:MakePopup() self.popup = true end
function Panel:SetKeyboardInputEnabled(on) self.keyboard = on end
function Panel:SetFont(f) self.font = f end
function Panel:SetText(t) self.text = t end
function Panel:SetTextColor() end
function Panel:IsHovered() return false end
function Panel:Remove() self.removed = true end
function Panel:GetParent() return self.parent end
vgui = { Create = function(class, parent)
    if failBuild then error("no Derma in this realm") end
    local panel = setmetatable({ class = class, parent = parent }, Panel)
    panels[#panels + 1] = panel
    return panel
end, GetHoveredPanel = function() return hovered end }

-- The companion's catalog as the RTX client module reads it (a Lua chunk returning { language = { english = text } }).
local CATALOG = [[return { fr = {
    ["NikNaks on the Workshop"] = "NikNaks sur le Workshop",
    ["Open NikNaks"] = "Ouvrir NikNaks",
} }]]
rawset(_G, "__NATIVELOADER_MENU_API", { read = function(name)
    if name == "nativeloader/nativeloader/i18n_data.lua" then return CATALOG end
    return nil
end })

local function alive(p)
    while p do
        if p.removed then return false end
        p = p.parent
    end
    return true
end
-- The note is the popup without the keyboard.
local function note() for _, p in ipairs(panels) do if p.popup and p.keyboard == false and alive(p) then return p end end end
local function inside(p, top)
    while p do
        if p == top then return true end
        p = p.parent
    end
    return false
end
local function button(text, top)
    for _, p in ipairs(panels) do
        if p.class == "DButton" and p.text == text and alive(p) and inside(p, top) then return p end
    end
    error("no button " .. text)
end
local function paint(top)
    drawn = {}
    for _, p in ipairs(panels) do if p.Paint and alive(p) and inside(p, top) then p.Paint(p, 100, 100) end end
    return table.concat(drawn, " ")
end
local function said(text)
    local n = 0
    for _, line in ipairs(logs) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end
local function looking() return timerAt(NAME) ~= nil end
local function frame()
    runTimers()
    local think = hooks["Think/" .. NAME]
    if think then think() end
end
local function later(seconds) now = now + seconds end
-- Frames 0.25 s apart for `seconds`.
local function run(seconds)
    for _ = 1, math.floor(seconds / 0.25 + 0.5) do
        later(0.25)
        frame()
    end
end
local function list(...)
    local out = {}
    for _, id in ipairs({ ... }) do out[#out + 1] = { wsid = id, title = "addon " .. id, mounted = true } end
    return out
end
local function verdict() return NativeLoaderNikNaksNote.Verdict() end

local chunk = assert(loadfile(SCRIPT))
local function start() chunk() end
-- The next start of the game: the menu's cookies stay, everything else is new.
local function restart()
    NativeLoaderNikNaksNote = nil
    for _, p in ipairs(panels) do p.removed = true end
    panels, hooks, commands, timers, logs = {}, {}, {}, {}, {}
    chunk()
end

if scenario == "shows" then
    addons = list("111", "222")
    start()
    run(5)
    eq(verdict(), nil, "one look at the list decides nothing")
    eq(note(), nil, "a note before the list kept its size")
    run(5)
    eq(verdict(), "not subscribed")
    local n = note()
    assert(n, "the note on the main menu")
    eq(n.keyboard, false, "the note never takes the keyboard")
    eq(n.x + n.w, width - 16, "the note's right edge")
    eq(n.y, 16, "the note's top")
    local text = paint(n)
    assert(text:find("NikNaks on the Workshop", 1, true), text)
    assert(text:find("RTX Remix reads map data with NikNaks, a library by Nak2. Please subscribe to it on the Workshop.", 1, true), text)
    -- One line of text under the title: each label is one line tall (20 in this mock).
    local lines = 0
    for _, p in ipairs(panels) do
        if p.class == "DPanel" and p.parent == n and p.h == 20 then lines = lines + 1 end
    end
    eq(lines, 2, "the title and the line each on one line")
    button("Open NikNaks", n)
    button("Hide", n)
    button("Don't show again", n)
    eq(said(ITEM .. "): not subscribed on this Steam account"), 1, "the verdict said once")
    -- Kept, not rebuilt, frame after frame.
    local count = #panels
    for _ = 1, 50 do frame() end
    eq(#panels, count, "panels made while nothing changed")
elseif scenario == "waits-for-the-list" then
    -- -noworkshop, or Steam has not listed the subscriptions: an empty list decides nothing.
    addons = {}
    start()
    run(180)
    eq(verdict(), nil, "an empty list is not known yet")
    eq(note(), nil, "a note without the list")
    eq(#logs, 0, "console lines")
    eq(lookups, 24, "a look every 5 seconds for 2 minutes")
    eq(looking(), false, "the looks end")
    run(60)
    eq(lookups, 24, "no looks after the two minutes")
    -- The subscriptions arrive and GMod mounts them: the looks start again.
    addons = list("111", "222")
    hooks["GameContentChanged/" .. NAME]()
    run(1)
    eq(verdict(), nil, "the first look at the new list")
    run(4)
    eq(verdict(), "not subscribed", "the list kept its size")
    assert(note(), "the note")
elseif scenario == "growing-list" then
    addons = list("111")
    start()
    run(5)
    addons = list("111", "222")
    run(5)
    eq(verdict(), nil, "a list still growing is not trusted")
    addons = list("111", "222", "333")
    run(5)
    eq(verdict(), nil, "still growing")
    eq(note(), nil, "a note while the list grows")
    run(5)
    eq(verdict(), "not subscribed", "the list kept its size")
    assert(note(), "the note")
elseif scenario == "hook-burst" then
    -- The menu says the subscriptions changed twice within a second: two looks a second apart at an unchanged list
    -- are not enough.
    addons = list("111")
    start()
    run(5)
    addons = list("111", "222")
    hooks["WorkshopSubscriptionsChanged/" .. NAME]()
    run(1)
    hooks["WorkshopSubscriptionsChanged/" .. NAME]()
    run(1)
    eq(verdict(), nil, "two looks a second apart")
    eq(note(), nil, "a note from them")
    run(4)
    eq(verdict(), "not subscribed", "the list kept its size for 4 seconds")
    assert(note(), "the note")
elseif scenario == "subscribed" then
    -- Subscribed, even switched off in GMod's own add-on list (mounted false).
    addons = list("111", "222")
    addons[#addons + 1] = { wsid = ITEM, title = "NikNaks", mounted = false }
    start()
    run(5)
    eq(verdict(), "subscribed", "the item in the list decides at once")
    eq(looking(), false, "the looks stop")
    run(180)
    eq(note(), nil, "a note to a subscribed account")
    eq(lookups, 1, "one look")
    hooks["WorkshopSubscriptionsChanged/" .. NAME]()
    hooks["GameContentChanged/" .. NAME]()
    run(10)
    eq(lookups, 1, "a later change looks no more")
    commands.nativeloader_niknaks_note()
    run(3)
    eq(note(), nil, "the console command never asks a subscribed account")
    eq(said("this Steam account subscribes to NikNaks"), 1, "the console says why")
    eq(said(ITEM .. "): subscribed on this Steam account"), 1, "the verdict said once")
elseif scenario == "steam-says-subscribed" then
    local answer = false
    steamworks.IsSubscribed = function(id)
        eq(id, ITEM, "the item asked about")
        return answer
    end
    start()
    run(10)
    eq(verdict(), nil, "IsSubscribed false with no list decides nothing")
    answer = true
    run(5)
    eq(verdict(), "subscribed", "steamworks.IsSubscribed is a second opinion")
    eq(note(), nil, "no note")
    -- One that fails is no answer: the list decides.
    restart()
    steamworks.IsSubscribed = function() error("not in this menu") end
    addons = list("111")
    run(10)
    eq(verdict(), "not subscribed", "the list decides")
elseif scenario == "game-and-loading" then
    addons = list("111")
    inGame = true
    start()
    run(10)
    eq(verdict(), "not subscribed")
    eq(note(), nil, "a note over a running game")
    inGame = false
    frame()
    assert(note(), "the note back on the main menu")
    loading = true
    frame()
    eq(note(), nil, "a note while a map loads")
    loading = false
    run(2) -- built again at the two-second look
    assert(note(), "the note after the load")
elseif scenario == "pbr-note" then
    addons = list("111")
    start()
    -- The PBR note's script runs after this one (name order): its global appears only then.
    local pbrUp = true
    NativeLoaderPbrNote = { Shown = function() return pbrUp end }
    run(10)
    eq(verdict(), "not subscribed")
    eq(note(), nil, "under the PBR note")
    run(20)
    eq(note(), nil, "while the PBR note is up")
    pbrUp = false
    frame()
    assert(note(), "the note once the PBR note is gone")
    run(9.5)
    assert(note(), "ten seconds from when it appeared")
    pbrUp = true -- nativeloader_pbr_note brings the PBR note back
    frame()
    eq(note(), nil, "never with the PBR note")
    run(30)
    pbrUp = false
    frame()
    assert(note(), "back with the time it had left")
    run(0.5)
    eq(note(), nil, "after its ten seconds")
    -- A PBR note that cannot answer does not keep this one away.
    commands.nativeloader_niknaks_note()
    NativeLoaderPbrNote.Shown = function() error("broken") end
    run(0.25)
    assert(note(), "shown")
elseif scenario == "ten-seconds" then
    addons = list("111")
    start()
    run(10)
    local n = note()
    assert(n, "the note")
    run(9.5)
    assert(note(), "the note before 10 seconds")
    hovered = button("Hide", n) -- the pointer over one of its buttons
    run(30)
    assert(note(), "the note while the pointer is over it")
    hovered = nil
    run(0.25)
    assert(note(), "the time it had left")
    run(0.5)
    eq(note(), nil, "the note after 10 seconds on screen")
    run(10)
    eq(note(), nil, "the note again before the next start")
    eq(cookies[COOKIE], nil, "the 10 seconds are not remembered past this start")
    commands.nativeloader_niknaks_note()
    run(0.25)
    assert(note(), "the console command shows the note again")
    run(9.5)
    assert(note(), "for another 10 seconds")
    run(1)
    eq(note(), nil, "and hides it again")
elseif scenario == "hide" then
    addons = list("111")
    start()
    run(10)
    button("Hide", note()).DoClick()
    eq(note(), nil, "the note after Hide")
    run(30)
    eq(note(), nil, "the note again before the next start")
    eq(cookies[COOKIE], nil, "Hide is not remembered past this start")
    restart()
    run(10)
    assert(note(), "the note at the next start")
elseif scenario == "never" then
    addons = list("111")
    start()
    run(10)
    button("Don't show again", note()).DoClick()
    eq(note(), nil, "the note after Don't show again")
    eq(cookies[COOKIE], "dismissed", "the choice is remembered")
    eq(looking(), false, "the looks stop")
    run(30)
    eq(note(), nil, "the note later")
    -- The next start keeps the choice and never looks at the subscriptions.
    restart()
    local before = lookups
    run(180)
    eq(note(), nil, "a note dismissed for good")
    eq(lookups, before, "looks at the subscriptions")
    eq(NativeLoaderNikNaksNote.State(), "dismissed")
    commands.nativeloader_niknaks_note()
    run(3)
    eq(note(), nil, "the console command keeps Don't show again")
    eq(said("nativeloader_niknaks_note_reset brings it back"), 1, "the console says why")
    commands.nativeloader_niknaks_note_reset()
    eq(cookies[COOKIE], "shown", "reset")
    run(10)
    assert(note(), "the note after the reset, once the list is known")
elseif scenario == "reset" then
    addons = list("111")
    start()
    run(10)
    button("Hide", note()).DoClick()
    commands.nativeloader_niknaks_note_reset()
    run(0.25)
    assert(note(), "the note after a reset of Hide")
    button("Don't show again", note()).DoClick()
    commands.nativeloader_niknaks_note_reset()
    eq(cookies[COOKIE], "shown", "reset")
    run(0.25)
    assert(note(), "the note after a reset of Don't show again")
elseif scenario == "open" then
    addons = list("111")
    start()
    run(10)
    button("Open NikNaks", note()).DoClick()
    eq(#opened, 1, "the address opened")
    eq(opened[1], URL, "NikNaks' address")
    eq(#viewed, 0, "steamworks.ViewFile, which shows nothing without the overlay")
    eq(said("NikNaks note: opening " .. URL), 1, "the console names the address")
    assert(note(), "the note stays")
    gui.OpenURL = function() error("no browser") end
    button("Open NikNaks", note()).DoClick()
    eq(#viewed, 1, "Steam's file view when gui.OpenURL fails")
    eq(viewed[1], ITEM, "NikNaks' item")
    gui.OpenURL = nil
    button("Open NikNaks", note()).DoClick()
    eq(#viewed, 2, "Steam's file view without gui.OpenURL")
elseif scenario == "later-subscription" then
    addons = list("111")
    start()
    run(10)
    assert(note(), "the note")
    -- The player subscribes in Steam's overlay, and GMod says the subscriptions changed.
    addons = list("111", ITEM)
    hooks["WorkshopSubscriptionsChanged/" .. NAME]()
    run(1)
    eq(verdict(), "subscribed", "decided a second later")
    eq(note(), nil, "the note closes")
    eq(looking(), false, "the looks stop")
    commands.nativeloader_niknaks_note()
    run(12)
    eq(note(), nil, "and stays closed")
    eq(said(ITEM .. "): subscribed on this Steam account"), 1, "the new verdict said")
elseif scenario == "open-then-subscribe" then
    addons = list("111")
    start()
    run(10)
    hovered = note() -- the pointer stays on the note: its time stops
    run(130)
    assert(note(), "the note")
    eq(looking(), false, "the first two minutes of looks are over")
    local before = lookups
    button("Open NikNaks", note()).DoClick()
    addons = list("111", ITEM) -- subscribed in the overlay; no hook needed
    run(5)
    eq(lookups, before + 1, "a look 5 seconds after Open")
    eq(verdict(), "subscribed")
    eq(note(), nil, "the note closes")
elseif scenario == "french" then
    convars.gmod_language = "fr"
    addons = list("111")
    start()
    run(10)
    local text = paint(note())
    assert(text:find("NikNaks sur le Workshop", 1, true), text)
    button("Ouvrir NikNaks", note())
    button("Hide", note()) -- untranslated text falls back to English
elseif scenario == "build-fails" then
    failBuild = true
    addons = list("111")
    start()
    run(10)
    eq(said("NikNaks note failed"), 1, "one console line")
    run(10)
    eq(said("NikNaks note failed"), 1, "no retry every frame")
elseif scenario == "once" then
    start()
    local first = NativeLoaderNikNaksNote
    local think = hooks["Think/" .. NAME]
    chunk()
    eq(NativeLoaderNikNaksNote, first, "a second run replaces nothing")
    eq(hooks["Think/" .. NAME], think, "the same hook")
elseif scenario == "not-menu" then
    addons = list("111")
    start()
    eq(NativeLoaderNikNaksNote, nil, "the note's table outside the menu realm")
    eq(next(hooks), nil, "hooks outside the menu realm")
    eq(#timers, 0, "timers outside the menu realm")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
