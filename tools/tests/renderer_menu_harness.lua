-- Runs the companion's menu script nativeloader/menu/renderer.lua in a mocked menu realm: the panel's state, the sample
-- count, the restart notice and what goes on in a game. Usage: luajit <this> <renderer.lua> <scenario>. See the .md.
local script, scenario = arg[1], arg[2]
local ACTIVE, DLSS, FSR, DLFG, REQUESTED, PREFERRED, SM3 = 1, 2, 4, 8, 32, 64, 128

MENU_DLL = scenario ~= "client"
local playing, loading, page = false, false, nil
local calls, lines, sent, timers, reads = {}, {}, {}, {}, 0
-- The runtime: its choice for the next map and the status word of the last frame.
local rtx, status, writes = true, 0, 0
local convars = { mat_antialias = 0, mat_aaquality = 0, r_worldlights = 4 }
-- What the console does with a command: "now", "refused" (GMod's own list, as for client Lua) or "lost".
local console = "now"

function IsInGame() return playing end
function IsInLoading() return loading end
function IsValid(x) return x ~= nil and x.gone ~= true end
function istable(x) return type(x) == "table" end
function isbool(x) return type(x) == "boolean" end
function isnumber(x) return type(x) == "number" end
function isstring(x) return type(x) == "string" end
function isfunction(x) return type(x) == "function" end
function MsgN(text) lines[#lines + 1] = text end
function GetConVarNumber(name) return assert(convars[name], name) end
function RunConsoleCommand(name, value)
    if scenario == "lights" and name == "r_worldlights" then
        assert(isstring(value))
        sent[#sent + 1] = value
        if console == "refused" then error("RunConsoleCommand: Command is blocked! (" .. name .. ")") end
        convars[name] = tonumber(value)
        return
    end
    assert(name == "mat_antialias" or name == "mat_aaquality", "a command nobody expects: " .. name)
    assert(value == "0", "MSAA was set back")
    sent[#sent + 1] = name
    if console == "refused" then error("RunConsoleCommand: Command is blocked! (" .. name .. ")") end
    if console == "now" then convars[name] = 0 end
end
util = { TableToJSON = function(t) page = t return "{" .. tostring(t.title) .. tostring(t.rtx) .. tostring(t.hidden) .. tostring(t.debugHidden) .. tostring(t.available) .. "}" end }
timer = { Create = function(id, delay, repeats, fn) assert(repeats == 0 and delay >= 1) timers[id] = fn end }
local html = { IsLoading = function() return page == "loading" end }
pnlMainMenu = { HTML = html, Call = function(_, code) calls[#calls + 1] = code end }
NativeLoaderLoadStatus = { Translate = function(text) return "<" .. text .. ">" end }

local function launch(value)
    if value ~= nil then assert(isbool(value)) rtx, writes = value, writes + 1 end
    return rtx
end
local state
nlengineguard = {
    LaunchRTXV1 = launch,
    RasterReadV1 = function()
        reads = reads + 1
        -- The size of the last Source frame stands above the bits.
        local size = status ~= 0 and 3840 * 2 ^ 16 + 2160 * 2 ^ 32 or 0
        return status + (rtx and 0 or PREFERRED) + size
    end,
    SourceStateV1 = function() return state, "why" end,
}
local function tick(count) for _ = 1, count or 1 do for _, fn in pairs(timers) do fn() end end end
local function msaa(count, grade) convars.mat_antialias, convars.mat_aaquality = count, grade or 0 end
local function last() return calls[#calls] end

if scenario == "client" then
    dofile(script)
    assert(NativeLoaderMapRenderer == nil and not next(timers))
elseif scenario == "choice" then
    state = "switchable"
    dofile(script)
    local menu = NativeLoaderMapRenderer
    tick()
    assert(page.available and page.rtx and not page.hidden and not page.debugHidden and not page.restart)
    assert(page.title == "<Map renderer>" and last():find("native%-loader%-diagnostics"))
    -- Nothing changed: the page is only asked to place the panel again.
    tick()
    assert(#calls == 2 and #last() < 250 and last():find("NativeLoaderMapSettings.place()", 1, true), "the page was built again")
    menu.Choose("0") assert(writes == 0)
    menu.Choose(false) assert(writes == 1 and page.rtx == false)
    menu.Hide(true) assert(page.debugHidden and not page.hidden)
    menu.Hide(false) assert(page.hidden and page.debugHidden)
    playing = true menu.Choose(true)
    playing, loading = false, true menu.Choose(true)
    assert(writes == 1 and not rtx)
    loading = false menu.Install()
    assert(page.rtx == false and page.hidden and page.debugHidden)
    -- Both come back with the next start.
    NativeLoaderMapRenderer, rtx = nil, true
    dofile(script)
    tick()
    assert(page.rtx and not page.hidden and not page.debugHidden)
elseif scenario == "game" then
    dofile(script)
    tick(3)
    local before = #calls
    loading = true
    tick()
    assert(#calls == before + 1 and last():find("leave()", 1, true), "the panel stays on the pause menu")
    loading, playing = false, true
    tick(600)
    assert(#calls == before + 1, "the page is worked on in a game")
    -- Without MSAA the runtime is not even asked.
    assert(reads == 0)
    playing = false
    tick()
    assert(#calls == before + 2 and last():find(".set(", 1, true), "the panel does not come back")
    -- A page that is loading, and a panel that is gone.
    page = "loading" tick() page = nil
    pnlMainMenu = nil tick()
elseif scenario == "old" then
    -- A package without the switch: no panel, and no word about MSAA. The diagnostics still get their button.
    nlengineguard = {}
    msaa(4)
    dofile(script)
    tick(3)
    assert(not page.available and not page.restart and #sent == 0 and #calls == 3)
    -- One that can only say which renderer the next map has.
    nlengineguard = { LaunchRTXV1 = launch }
    tick(2)
    assert(page.available and table.concat(sent, ",") == "mat_antialias" and convars.mat_antialias == 0)
    nlengineguard = nil
    msaa(4)
    tick()
    assert(#sent == 1)
elseif scenario == "state" then
    for _, name in ipairs({ "fixed", "refused" }) do
        state, NativeLoaderMapRenderer, calls = name, nil, {}
        dofile(script)
        tick(5)
        assert(page.available == false, name .. " offers a renderer")
        assert(page.restart == (name == "refused"), name)
        NativeLoaderMapRenderer.Choose(false)
        assert(writes == 0 and rtx, name .. " took a choice")
        local built = 0
        for _, code in ipairs(calls) do if code:find(".set(", 1, true) then built = built + 1 end end
        assert(built == 1)
    end
    assert(page.title == "<RTX Remix needs one restart>" and page.note:find("Quit the game and start it once more", 1, true))
    NativeLoaderMapRenderer.Hide(false)
    assert(page.hidden and page.restart)
elseif scenario == "msaa" then
    -- Set before the start: gone before a map can load, both values, once.
    msaa(4, 2)
    dofile(script)
    assert(table.concat(sent, ",") == "mat_aaquality,mat_antialias" and convars.mat_antialias == 0 and #lines == 1, "not at the menu")
    tick(20)
    assert(#sent == 2)
    -- Set by the player while RTX is on, at the menu and in a map: each time once.
    msaa(8) tick(5) assert(#sent == 3)
    playing = true
    msaa(2) tick(5) assert(#sent == 4 and convars.mat_antialias == 0)
    -- No new buffers while a map loads, only after it.
    playing, loading = false, true
    msaa(4) tick(5) assert(#sent == 4)
    loading, playing = false, true
    tick() assert(#sent == 5 and convars.mat_antialias == 0)
elseif scenario == "source" then
    -- Vanilla without reconstruction: the player's MSAA stays, at the menu and in the map.
    dofile(script)
    NativeLoaderMapRenderer.Choose(false)
    msaa(4) tick(5) assert(#sent == 0)
    playing, status = true, ACTIVE + REQUESTED + SM3
    tick(5) assert(#sent == 0 and convars.mat_antialias == 4)
    -- The player selects reconstruction after setting MSAA. No successful submission can precede the reset.
    status = status + 256
    tick(3) assert(convars.mat_antialias == 0 and #sent == 1)
    status = ACTIVE + REQUESTED + SM3
    tick(3) assert(convars.mat_antialias == 0 and #sent == 1)
    sent = {}
    -- An upscaler or a generator in the frame that was drawn needs it off. Nothing ever sets it back.
    for i, bit_ in ipairs({ DLSS, FSR, DLFG, 16 }) do
        msaa(4) status = ACTIVE + REQUESTED + SM3 + bit_
        tick(3) assert(#sent == i and convars.mat_antialias == 0, "bit " .. bit_)
        status = ACTIVE + REQUESTED + SM3
        tick(3) assert(#sent == i and convars.mat_antialias == 0)
    end
    -- Back to RTX, in the map and by choice at the menu.
    msaa(4) tick(3) assert(#sent == 4)
    rtx, status = true, 0
    tick() assert(#sent == 5 and convars.mat_antialias == 0)
    playing, rtx = false, false
    msaa(2) tick(2) assert(#sent == 5)
    NativeLoaderMapRenderer.Choose(true)
    assert(#sent == 6 and convars.mat_antialias == 0, "the choice of RTX waits for the timer")
elseif scenario == "lights" then
    -- A session that traces with two lights a model. Source has its four while it is on the screen, and nothing else asks.
    convars.r_worldlights = 2
    dofile(script)
    playing = true
    tick(30) assert(#sent == 0, "more lights for a traced picture")
    for visit = 1, 2 do
        status = REQUESTED tick() assert(#sent == 2 * visit - 2, "before the first Source picture")
        status = ACTIVE + REQUESTED + SM3
        tick(30) assert(#sent == 2 * visit - 1 and convars.r_worldlights == 4)
        rtx, status = true, 0
        tick(30) assert(#sent == 2 * visit and convars.r_worldlights == 2, "the session's own number")
    end
    -- The engine guard changes the number together with the materials. The picture is Source's before and after that.
    local source = false
    nlengineguard.SourceShadersV1 = function() return source end
    for _ = 1, 2 do
        status = ACTIVE + REQUESTED + SM3 tick(3)
        source, convars.r_worldlights = true, 4 tick(5)
        source, convars.r_worldlights = false, 2 tick(5)
        status = 0 tick(5)
    end
    assert(#sent == 4 and convars.r_worldlights == 2, "changed what the guard had set")
    -- One that could not change it.
    status, source = ACTIVE + REQUESTED, true tick(5) assert(#sent == 5 and convars.r_worldlights == 4)
    source = false tick(5) assert(#sent == 6 and convars.r_worldlights == 2)
    nlengineguard.SourceShadersV1 = nil
    -- What the player types during a visit stays.
    status = ACTIVE + REQUESTED tick() convars.r_worldlights = 3 tick(5)
    status = 0 tick(5)
    assert(#sent == 7 and convars.r_worldlights == 3)
    -- A game that refuses it is asked once a visit, and not told to go back to what it never left.
    convars.r_worldlights, console = 2, "refused"
    status = ACTIVE + REQUESTED tick(30)
    status = 0 tick(30)
    assert(#sent == 8 and convars.r_worldlights == 2)
    -- An engine guard that cannot say what is on the screen.
    nlengineguard.RasterReadV1 = nil
    tick(5) assert(#sent == 8)
elseif scenario == "refused" or scenario == "lost" then
    console = scenario
    msaa(4)
    dofile(script)
    tick(50)
    assert(#sent == 3, "asked " .. #sent .. " times")
    assert(#lines == 2 and lines[2]:find("video options", 1, true), "not said, or said again and again")
    -- The player turned it off and on again: that is a new change.
    msaa(0) tick() console = "now"
    msaa(4) tick()
    assert(#sent == 4 and convars.mat_antialias == 0)
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
