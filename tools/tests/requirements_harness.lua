-- Runs the companion's real nativeloader/menu/requirements.lua (ADR 0335) in a mocked menu realm: GMod's problem
-- functions, Problems window and main menu warning sign (as garrysmod/lua/menu/problems/*.lua and mainmenu.lua build
-- them), the RTX client module's system(), the loader's start-up report, timers, cookies, console commands, Derma.
-- Usage: luajit <this> <repo> <scenario>. See the adjacent .md.
local root, scenario = ...
local SCRIPT = root .. "/companion/nativeloader/lua/nativeloader/menu/requirements.lua"
local MIB, GIB = 1048576, 1073741824

local cookies, convars, logs, panels, timers, commands = {}, { gmod_language = "en" }, {}, {}, {}, {}
local status, facts, noSystemApi, systemCalls = nil, nil, false, 0
-- Numeric convars as GetConVarNumber reads them (GMod answers 0 for a convar it does not know).
local numbers = {}
-- The menu realm's RunConsoleCommand: every call recorded; mat_picmip set at once, as the engine's next frame does, or
-- held until flushCommands() (holdCommands), or no such function (noConsoleCommand). SysTime is a clock moved by hand.
local clockNow = 100
local consoleCalls, pendingCommands, holdCommands, noConsoleCommand = {}, {}, false, false
local function applyCommand(name, value) if name == "mat_picmip" then numbers.mat_picmip = tonumber(value) end end
local function consoleCommand(name, ...)
    consoleCalls[#consoleCalls + 1] = { name, ... }
    if holdCommands then pendingCommands[#pendingCommands + 1] = { name, ... } else applyCommand(name, ...) end
end
local function flushCommands()
    for _, held in ipairs(pendingCommands) do applyCommand(held[1], held[2]) end
    pendingCommands = {}
end
function SysTime() return clockNow end

local function eq(a, b, what) if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end
local function has(text, part, what)
    if not tostring(text):find(part, 1, true) then error((what or "text") .. ": no '" .. part .. "' in: " .. tostring(text), 2) end
end
-- A size's no-break space read as a space.
local function plain(text) return (string.gsub(tostring(text), "\194\160", " ")) end
local function hasnt(text, part, what)
    if tostring(text):find(part, 1, true) then error((what or "text") .. ": unexpected '" .. part .. "' in: " .. tostring(text), 2) end
end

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
local screenW, screenH = 1920, 1080
function ScrW() return screenW end
function ScrH() return screenH end
TOP = 4
function CompileString(source, name) return loadstring(source, name) end
function GetConVar(name)
    if convars[name] == nil then return nil end
    return { GetString = function() return convars[name] end }
end
function GetConVarNumber(name) return tonumber(numbers[name]) or 0 end
cookie = {
    GetString = function(key, default) local v = cookies[key] if v == nil then return default end return v end,
    Set = function(key, value) cookies[key] = tostring(value) end,
}
-- The status report is read whole and decoded by util.JSONToTable: the mock hands over the table.
file = { Read = function(name, path)
    if name == "native-loader/status.json" and path == "DATA" then return status and "{status}" or nil end
    return nil
end }
util = { JSONToTable = function(text) return text == "{status}" and status or nil end }
timer = {
    Create = function(name, delay, reps, fn) timers[name] = { delay = delay, reps = reps, fn = fn } end,
    Remove = function(name) timers[name] = nil end,
}
concommand = { Add = function(name, fn) commands[name] = fn end }
-- Text measures with the font's size: about half its height per character, its height per line.
local fontSizes, currentFont = {}, nil
surface = {
    CreateFont = function(name, data) fontSizes[name] = data.size end,
    SetFont = function(name) currentFont = name end,
    GetTextSize = function(text)
        local size = fontSizes[currentFont] or 20
        return math.floor(#text * size * 0.45), size
    end,
    SetDrawColor = function() end, DrawRect = function() end,
}
local drawn = {}
draw = { RoundedBox = function() end, SimpleText = function(text) drawn[#drawn + 1] = text end }
-- GMod's English phrases of the problems the script leaves out (garrysmod/resource/localization/en).
local PHRASES = {
    ["#problem.no_hdr"] = "Your GPU does not support High Dynamic Range (HDR) lighting. Certain maps will have no lighting.",
    ["#problem.no_ps14"] = "Your GPU does not support Pixel Shaders 1.4. Expect severe graphical issues.",
    ["#problem.no_ps20"] = "Your GPU does not support Pixel Shaders 2.0. Expect graphical issues.",
    ["#problem.no_vs20"] = "Your GPU does not support Vertex Shaders 2.0. Expect graphical issues.",
    ["#problem.mat_specular"] = "Specular reflections are turned off. Certain models will look incorrect.",
    ["#problem.mat_bumpmap"] = "Bumpmapping is turned off. Certain models will look incorrect.",
    ["#problem.gmod_mcore_test"] = "Notice: Multicore rendering is enabled.",
    ["#problem.screen_res"] = "Your screen resolution is too low.",
}
language = { GetPhrase = function(text) return PHRASES[text] or text end }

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
function Panel:SetFont(f) self.font = f end
function Panel:SetText(t) self.text = t end
function Panel:SetTextColor() end
function Panel:SetVisible(v) self.visible = v end
function Panel:IsHovered() return false end
function Panel:Remove() self.removed = true end
function Panel:Dock(where) self.dock = where end
function Panel:InvalidateLayout() self.invalidated = (self.invalidated or 0) + 1 end
-- DPropertySheet
function Panel:AddSheet(label, panel, icon)
    local tab = { name = label, Image = { SetImage = function(image, material) image.material = material end, material = icon } }
    local sheet = { Name = label, Tab = tab, Panel = panel }
    panel.parent = self
    self.Items[#self.Items + 1] = sheet
    if not self.active then self.active = tab end
    return sheet
end
function Panel:SetActiveTab(tab) self.active = tab end
function Panel:SwitchToName(name)
    for _, sheet in ipairs(self.Items) do if sheet.Name == name then self.active = sheet.Tab end end
end
local controls = {}
vgui = {
    Create = function(class, parent)
        local control = controls[class]
        if control then
            -- garrysmod/lua/includes/extensions/client/panel/scriptedpanels.lua: the base, the control's fields merged
            -- in at creation, then Init.
            local panel = vgui.Create(control.Base, parent)
            for key, value in pairs(control) do panel[key] = value end
            panel.ClassName = class
            if panel.Init then panel:Init() end
            return panel
        end
        local panel = setmetatable({ class = class, parent = parent }, Panel)
        if class == "DPropertySheet" then panel.Items = {} end
        panels[#panels + 1] = panel
        return panel
    end,
    GetControlTable = function(class) return controls[class] end,
}
local function alive(p)
    while p do
        if p.removed then return false end
        p = p.parent
    end
    return true
end
local function popup() for _, p in ipairs(panels) do if p.popup and alive(p) then return p end end end

-- GMod's problems.lua and mainmenu.lua, as far as the script meets them: Problems by id (or text) and ErrorLog, the
-- count the main menu's warning sign shows (RecountProblems: every Lua error and problem, the highest severity), the
-- Problems window (problems_pnl.lua) with its three tabs, OpenProblemsPanel on the Lua errors when there are any.
local badge
local function gmodProblems()
    Problems, ErrorLog = {}, {}
    badge = nil
    pnlMainMenu = setmetatable({ class = "MainMenuPanel" }, Panel)
    function pnlMainMenu:SetProblemCount(count, severity) badge = { count = count, severity = severity } end
    local function recount()
        local count, severity = 0, 0
        for _, list in ipairs({ ErrorLog, Problems }) do
            for _, item in pairs(list) do
                count = count + 1
                severity = math.max(severity, item.severity or 0)
            end
        end
        pnlMainMenu:SetProblemCount(count, severity)
    end
    function FireProblem(prob)
        local id = prob.id or prob.text
        Problems[id] = prob
        recount()
    end
    function ClearProblem(id)
        if not Problems[id] then return end
        Problems[id] = nil
        recount()
    end
    function FireLuaError(text)
        ErrorLog[text] = { text = text, severity = 1 }
        recount()
    end
    controls.ProblemsPanel = { Base = "EditablePanel", Init = function(self)
        self.Tabs = vgui.Create("DPropertySheet", self)
        self.Tabs:AddSheet("#problems.lua_errors", vgui.Create("Panel", self), "icon16/error.png")
        self.Tabs:AddSheet("#problems.problems", vgui.Create("DScrollPanel", self), "icon16/tick.png")
        self.Tabs:AddSheet("#permissions.title", vgui.Create("PermissionViewer", self), "icon16/lock.png")
    end }
    local window
    function OpenProblemsPanel()
        if IsValid(window) then window:Remove() end
        window = vgui.Create("ProblemsPanel")
        if next(ErrorLog) == nil then window.Tabs:SwitchToName("#problems.problems") end
    end
    function OpenedWindow() return window end
    -- At the menu's start: the hardware checks once, the configuration checks once a second; an RTX start's eight and
    -- one that is not RTX's.
    FireProblem({ text = "#problem.no_hdr", type = "hardware" })
    FireProblem({ text = "#problem.no_ps14", type = "hardware" })
    FireProblem({ text = "#problem.no_ps20", type = "hardware" })
    FireProblem({ text = "#problem.no_vs20", type = "hardware" })
    FireProblem({ id = "mat_dxlevel", text = "Your DirectX level is set to an unsupported value '80'.", type = "config" })
    FireProblem({ id = "mat_bumpmap", text = "#problem.mat_bumpmap", type = "config", fix = function() end })
    FireProblem({ id = "mat_specular", text = "#problem.mat_specular", type = "config", fix = function() end, severity = 1 })
    FireProblem({ id = "gmod_mcore_test", text = "#problem.gmod_mcore_test", type = "config" })
    FireProblem({ id = "screen_res", text = "#problem.screen_res", type = "config" })
end

local catalogSource
local function run(menu)
    MENU_DLL = menu ~= false
    NativeLoaderRequirements = nil
    panels, timers, commands, logs, pendingCommands = {}, {}, {}, {}, {}
    RunConsoleCommand = not noConsoleCommand and consoleCommand or nil
    gmodProblems()
    __NATIVELOADER_MENU_API = { read = function(name)
        if name == "nativeloader/nativeloader/i18n_data.lua" then return catalogSource end
    end }
    if not noSystemApi then
        __NATIVELOADER_MENU_API.system = function()
            systemCalls = systemCalls + 1
            if facts == nil then return nil, "system facts are unavailable in this realm" end
            return facts
        end
    end
    dofile(SCRIPT)
    __NATIVELOADER_MENU_API = nil
end
-- The RTX Remix tab of a window: its sheet, its view, and what it draws once laid out at a width.
local function rtxTab(window)
    for _, sheet in ipairs(window.Tabs.Items) do if sheet.Name == "RTX Remix" then return sheet end end
end
local function tabView(sheet)
    for _, p in ipairs(panels) do if p.parent == sheet.Panel and p.class == "DPanel" then return p end end
end
local function tabText(sheet, width)
    local view = tabView(sheet)
    view.wide = nil
    view.PerformLayout(view, width or 1400, 0)
    drawn = {}
    view.Paint(view)
    return plain(table.concat(drawn, " ")), view
end
-- The tab's buttons in the order the script makes them: the minimum specification warning's, then the Texture detail
-- warning's.
local function tabButtons(view)
    local out = {}
    for _, p in ipairs(panels) do if p.parent == view and p.class == "DButton" then out[#out + 1] = p end end
    return out
end
local function tabButton(view) return tabButtons(view)[1] end
local function textureButton(view) return tabButtons(view)[2] end
local function activeName(window) return window.Tabs.active and window.Tabs.active.name end

-- This PoC's computer (above the minimum) and one below it in every way, as the module reports them.
local function above()
    return {
        windows = { major = 10, minor = 0, build = 26300 },
        processor = { name = "AMD Ryzen 9 9950X3D 16-Core Processor", vendor = "AuthenticAMD", family = 26, model = 68, cores = 16, threads = 32 },
        memory = { installed = 64 * GIB, usable = 63116 * MIB },
        graphics = { { name = "NVIDIA GeForce RTX 5090", vendor = 0x10DE, dedicated = 32187 * MIB },
                     { name = "AMD Radeon(TM) Graphics", vendor = 0x1002, dedicated = 512 * MIB } },
    }
end
local function belowAll()
    return {
        windows = { major = 10, minor = 0, build = 19045 },
        processor = { name = "Intel(R) Core(TM) i7-9700K CPU @ 3.60GHz", vendor = "GenuineIntel", family = 6, model = 158, cores = 8, threads = 8 },
        memory = { installed = 8 * GIB, usable = 7900 * MIB },
        graphics = { { name = "NVIDIA GeForce GTX 1660 SUPER", vendor = 0x10DE, dedicated = 6 * GIB - 150 * MIB } },
    }
end

if scenario == "hidden" then
    -- GMod's eight warnings an RTX start causes leave the list and the warning sign's count; others stay; what GMod
    -- raises later is left out too, and GMod clearing one ends it.
    facts = above()
    run()
    eq(badge.count, 1, "the warning sign's count")
    eq(Problems.screen_res ~= nil, true, "a warning that is not RTX's")
    for _, id in ipairs({ "#problem.no_hdr", "#problem.no_ps14", "#problem.no_ps20", "#problem.no_vs20", "mat_dxlevel",
                          "mat_bumpmap", "mat_specular", "gmod_mcore_test" }) do
        eq(Problems[id], nil, "still listed: " .. id)
        eq(NativeLoaderRequirements.Hidden()[id] ~= nil, true, "not recorded as left out: " .. id)
    end
    -- GMod's once-a-second checks: the RTX ones stay out (with their Quick fix), another comes in.
    FireProblem({ id = "mat_specular", text = "#problem.mat_specular", type = "config", fix = function() end })
    FireProblem({ id = "mat_dxlevel", text = "Your DirectX level is set to an unsupported value '80'.", type = "config" })
    FireProblem({ id = "voice_fadeouttime", text = "#problem.voice_fadeouttime", type = "config", fix = function() end })
    eq(Problems.mat_specular, nil, "mat_specular came back")
    eq(Problems.mat_dxlevel, nil, "mat_dxlevel came back")
    eq(Problems.voice_fadeouttime ~= nil, true, "another warning was held back")
    eq(badge.count, 2, "the count after GMod's checks")
    eq(badge.severity, 0, "a severity without a warning")
    -- The player turned specular reflections on: GMod clears it, and it is no longer listed as left out.
    ClearProblem("mat_specular")
    eq(NativeLoaderRequirements.Hidden().mat_specular, nil, "a cleared warning is still listed as left out")
    has(logs[#logs], "GMod's warnings left out: #problem.no_ps14, #problem.no_hdr", "start line")
    -- GMod's menu Lua loaded again (menu_reload) defines its functions and main menu anew: the watchdog wraps them again.
    gmodProblems()
    eq(badge.count, 9, "the reloaded menu's count")
    timers.NativeLoaderRequirementsWrap.fn()
    eq(badge.count, 1, "the count after the watchdog")
    FireProblem({ text = "#problem.no_hdr", type = "hardware" })
    eq(Problems["#problem.no_hdr"], nil, "a reloaded menu's warning came back")
elseif scenario == "tab" then
    -- GMod's Problems window gains an RTX Remix tab after its own three: the minimum specification against this
    -- computer, and what was left out of the Problems tab, in GMod's own words.
    facts = above()
    run()
    OpenProblemsPanel()
    local window = OpenedWindow()
    eq(#window.Tabs.Items, 4, "tabs")
    eq(window.Tabs.Items[1].Name, "#problems.lua_errors", "GMod's own tabs first")
    local sheet = rtxTab(window)
    eq(sheet ~= nil, true, "no RTX Remix tab")
    eq(sheet.Tab.Image.material, "icon16/monitor.png", "icon")
    eq(activeName(window), "#problems.problems", "the window opened on another tab")
    local shown, view = tabText(sheet)
    has(shown, "Minimum specification", "title")
    has(shown, "Operating system - Meets the minimum", "Windows")
    has(shown, "This computer: Windows 11, build 26300", "Windows")
    has(shown, "Minimum: Windows 11, 64-bit", "Windows minimum")
    has(shown, "This computer: AMD Ryzen 9 9950X3D 16-Core Processor, 16 cores", "processor")
    has(shown, "Minimum: Intel Core i5-10600K or AMD Ryzen 5 5600X", "processor minimum")
    has(shown, "This computer: 64 GB installed", "memory")
    has(shown, "Minimum: 16 GB", "memory minimum")
    -- The card RTX Remix uses, not the integrated one; 32,187 MiB reads as the 32 GB it is.
    has(shown, "This computer: NVIDIA GeForce RTX 5090 with 32 GB of video memory", "graphics")
    has(shown, "Minimum: NVIDIA GeForce RTX 3060 8 GB Laptop GPU or AMD Radeon RX 6700 XT 12 GB, with at least 8 GB of video memory", "graphics minimum")
    has(shown, "This computer meets the minimum specification.", "verdict")
    hasnt(shown, "Below the minimum", "a check below")
    hasnt(shown, "Dismiss", "a warning above the minimum")
    eq(tabButton(view).visible, false, "a Dismiss button above the minimum")
    has(shown, "GMod's warnings while RTX Remix is on", "left out")
    has(shown, "Left out in this start:", "left out")
    has(shown, "- Your GPU does not support Pixel Shaders 1.4. Expect severe graphical issues.", "GMod's words")
    has(shown, "- Your DirectX level is set to an unsupported value '80'.", "the formatted one")
    has(shown, "- Specular reflections are turned off. Certain models will look incorrect.", "specular")
    hasnt(shown, "screen resolution", "a warning that was not left out")
    -- At 4K the text is twice the size, so it takes about twice the height.
    local _, small = tabText(sheet, 1400)
    local smallTall = small:GetTall()
    screenW, screenH = 3840, 2160
    OpenProblemsPanel()
    local _, big = tabText(rtxTab(OpenedWindow()), 2800)
    eq(big:GetTall() > smallTall * 1.6, true, "the tab did not scale with the screen")
    screenW, screenH = 1920, 1080
    -- The console command opens the window on the tab, or as the warning sign does.
    commands.nativeloader_requirements_open(nil, nil, {})
    has(logs[#logs], "the Problems window opened on the RTX Remix tab", "open")
    eq(activeName(OpenedWindow()), "RTX Remix", "the command's tab")
    commands.nativeloader_requirements_open(nil, nil, { "problems" })
    has(logs[#logs], "the Problems window opened as the warning sign opens it", "open problems")
    eq(activeName(OpenedWindow()), "#problems.problems", "GMod's own tab")
elseif scenario == "meets" then
    -- Above the minimum: nothing on the warning sign, no popup; the command prints the facts.
    facts = above()
    run()
    eq(badge.count, 1, "the warning sign counts only GMod's own")
    eq(NativeLoaderRequirements.Warning(), false, "a warning above the minimum")
    eq(popup(), nil, "a card")
    has(logs[#logs], "verdict ok (windows ok, processor ok, memory ok, graphics ok)", "start line")
    has(logs[#logs], "AMD Ryzen 9 9950X3D 16-Core Processor (AuthenticAMD, family 26", "start line facts")
    has(logs[#logs], "NVIDIA GeForce RTX 5090 (vendor 0x10DE, 32187 MiB)", "start line adapters")
    has(logs[#logs], "warning none", "start line warning")
    eq(systemCalls > 0, true, "system was not asked")
    commands.nativeloader_requirements()
    has(logs[#logs], "verdict ok", "command")
elseif scenario == "below" then
    -- Below the minimum in every way: the warning counts on the warning sign, the window opens on the RTX Remix tab with
    -- the warning and its Dismiss button; no card opens over the main menu.
    facts = belowAll()
    run()
    eq(popup(), nil, "a card over the main menu")
    eq(timers.NativeLoaderRequirements, nil, "a start timer")
    eq(badge.count, 2, "the warning sign's count: GMod's one and the warning")
    eq(badge.severity, 1, "the warning's severity")
    has(logs[#logs], "warning on the warning sign", "start line")
    -- GMod raising or clearing problems keeps the warning in the count.
    FireProblem({ id = "voice_fadeouttime", text = "#problem.voice_fadeouttime", type = "config" })
    eq(badge.count, 3, "the count after GMod raised one")
    ClearProblem("voice_fadeouttime")
    eq(badge.count, 2, "the count after GMod cleared it")
    -- The warning sign opens the window on the RTX Remix tab.
    OpenProblemsPanel()
    local window = OpenedWindow()
    eq(activeName(window), "RTX Remix", "the tab the warning sign opens")
    local sheet = rtxTab(window)
    eq(sheet.Tab.Image.material, "icon16/error.png", "icon below the minimum")
    local text, view = tabText(sheet)
    has(text, "Operating system - Below the minimum", "Windows")
    has(text, "This computer: Windows 10, build 19045", "Windows")
    has(text, "Processor - Below the minimum", "processor")
    has(text, "This computer: Intel(R) Core(TM) i7-9700K CPU @ 3.60GHz, 8 cores", "processor")
    has(text, "Memory - Below the minimum", "memory")
    has(text, "Graphics card - Below the minimum", "graphics")
    has(text, "This computer: NVIDIA GeForce GTX 1660 SUPER with 6 GB of video memory", "graphics")
    has(text, "This computer is below the minimum specification for RTX Remix", "the warning's title")
    has(text, "Your hardware is not supported, and RTX Remix is expected to break on this computer", "the warning")
    local button = tabButton(view)
    eq(button.visible, true, "no Dismiss button")
    eq(button.text, "Dismiss", "the button")
    -- Lua errors still come first, as GMod opens them.
    FireLuaError("lua/autorun/broken.lua:1: attempt to call a nil value")
    OpenProblemsPanel()
    eq(activeName(OpenedWindow()), "#problems.lua_errors", "Lua errors before the warning")
    eq(badge.count, 3, "the count with a Lua error")
    ErrorLog = {}
    -- Dismiss: kept with the parts that fall short, out of the count, the tab says so and offers the warning back.
    OpenProblemsPanel()
    window = OpenedWindow()
    sheet = rtxTab(window)
    text, view = tabText(sheet)
    tabButton(view).DoClick()
    eq(cookies["nativeloader.requirements-notice"], "dismissed:windows,processor,memory,graphics", "the choice")
    eq(badge.count, 1, "the count after Dismiss")
    eq(badge.severity, 0, "the severity after Dismiss")
    eq(sheet.Tab.Image.material, "icon16/monitor.png", "icon after Dismiss")
    text = tabText(sheet)
    has(text, "You dismissed this warning: the main menu's warning sign no longer counts it.", "the dismissed note")
    hasnt(text, "Your hardware is not supported", "the warning after Dismiss")
    has(text, "Graphics card - Below the minimum", "the parts stay")
    eq(tabButton(view).text, "Show the warning again", "the button after Dismiss")
    -- The next start: not counted, the window opens as GMod opens it.
    run()
    eq(badge.count, 1, "a dismissed warning in the count")
    has(logs[#logs], "warning dismissed", "start line")
    OpenProblemsPanel()
    window = OpenedWindow()
    eq(activeName(window), "#problems.problems", "a dismissed warning took the window")
    sheet = rtxTab(window)
    text, view = tabText(sheet)
    has(text, "You dismissed this warning", "the note at the next start")
    -- Show the warning again: counted again.
    tabButton(view).DoClick()
    eq(cookies["nativeloader.requirements-notice"], "", "shown again")
    eq(badge.count, 2, "the count after Show the warning again")
    has(tabText(sheet), "Your hardware is not supported", "the warning shown again")
    -- Dismissed, then the memory upgraded: the rest still falls short, so the warning comes back with what is left.
    tabButton(view).DoClick()
    facts = belowAll()
    facts.memory = { installed = 32 * GIB, usable = 31 * GIB }
    run()
    eq(badge.count, 2, "the warning after an upgrade")
    OpenProblemsPanel()
    text = tabText(rtxTab(OpenedWindow()))
    has(text, "Memory - Meets the minimum", "the upgraded memory")
    has(text, "Your hardware is not supported", "the warning after an upgrade")
    commands.nativeloader_requirements_reset()
    eq(cookies["nativeloader.requirements-notice"], "", "reset")
elseif scenario == "rules" then
    -- The specification's rules, one computer part at a time.
    facts = above()
    run()
    local model = NativeLoaderRequirements.GraphicsModel
    local NV, RADEON, INTEL = 0x10DE, 0x1002, 0x8086
    local cases = {
        { "NVIDIA GeForce RTX 3060 Laptop GPU", NV, "ok" }, { "NVIDIA GeForce RTX 3060 Ti", NV, "ok" },
        { "NVIDIA GeForce RTX 3060TI", NV, "ok" }, { "NVIDIA GeForce RTX 3090 Ti", NV, "ok" },
        { "NVIDIA GeForce RTX 3050", NV, "below" }, { "NVIDIA GeForce RTX 3050 Ti Laptop GPU", NV, "below" },
        { "NVIDIA GeForce RTX 2080 Ti", NV, "below" }, { "NVIDIA GeForce RTX 2060 SUPER", NV, "below" },
        { "NVIDIA GeForce RTX 4050 Laptop GPU", NV, "ok" }, { "NVIDIA GeForce RTX 4060", NV, "ok" },
        { "NVIDIA GeForce RTX 5050", NV, "ok" }, { "NVIDIA GeForce RTX 5090 D", NV, "ok" },
        { "NVIDIA RTX A4000", NV, "ok" }, { "NVIDIA RTX 2000 Ada Generation", NV, "ok" },
        { "NVIDIA RTX PRO 6000 Blackwell Workstation Edition", NV, "ok" }, { "Quadro RTX 4000", NV, "below" },
        { "NVIDIA TITAN RTX", NV, "below" }, { "NVIDIA GeForce GTX 1080 Ti", NV, "below" },
        { "NVIDIA GeForce MX450", NV, "below" },
        { "AMD Radeon RX 6700 XT", RADEON, "ok" }, { "AMD Radeon RX 6700", RADEON, "ok" },
        { "AMD Radeon RX 6750 GRE 10GB", RADEON, "ok" }, { "AMD Radeon RX 6950 XT", RADEON, "ok" },
        { "AMD Radeon RX 6800M", RADEON, "ok" }, { "AMD Radeon RX 6650 XT", RADEON, "below" },
        { "AMD Radeon RX 6600M", RADEON, "below" }, { "AMD Radeon RX 7600", RADEON, "ok" },
        { "AMD Radeon RX 7600M XT", RADEON, "ok" }, { "AMD Radeon RX 7900 XTX", RADEON, "ok" },
        { "AMD Radeon RX 7400", RADEON, "below" }, { "AMD Radeon RX 9070 XT", RADEON, "ok" },
        { "AMD Radeon RX 9060 XT", RADEON, "ok" }, { "AMD Radeon RX 5700 XT", RADEON, "below" },
        { "Radeon RX 580 Series", RADEON, "below" }, { "AMD Radeon RX Vega 64", RADEON, "below" },
        { "AMD Radeon PRO W6800", RADEON, "ok" }, { "AMD Radeon Pro W5700", RADEON, "below" },
        { "AMD Radeon(TM) Graphics", RADEON, "below" }, { "AMD Radeon 780M Graphics", RADEON, "below" },
        { "AMD Radeon RX 10070 XT", RADEON, "unknown" },
        { "Intel(R) Arc(TM) B580 Graphics", INTEL, "below" }, { "Intel(R) UHD Graphics 770", INTEL, "below" },
        { "VMware SVGA 3D", 0x15AD, "below" },
    }
    for _, case in ipairs(cases) do eq(model(case[1], case[2]), case[3], case[1]) end
    local generation = NativeLoaderRequirements.IntelGeneration
    eq(generation("Intel(R) Core(TM) i5-10600K CPU @ 4.10GHz"), 10, "10600K")
    eq(generation("12th Gen Intel(R) Core(TM) i7-12700K"), 12, "12700K")
    eq(generation("13th Gen Intel(R) Core(TM) i5-13420H"), 13, "13420H")
    eq(generation("Intel(R) Core(TM) i9-9900K CPU @ 3.60GHz"), 9, "9900K")
    eq(generation("Intel(R) Core(TM) i7-980X CPU @ 3.33GHz"), 1, "980X")
    eq(generation("Intel(R) Core(TM) Ultra 7 265K"), 20, "Ultra")
    eq(generation("Intel(R) Core(TM) 7 150U"), 20, "Core 7")
    eq(generation("Intel(R) Xeon(R) W-2295 CPU @ 3.00GHz"), nil, "Xeon")
    eq(generation("Intel(R) Core(TM) i7 CPU 920 @ 2.67GHz"), nil, "the first Core i7")
    -- Whole computers: each part on its own.
    local evaluate = NativeLoaderRequirements.Evaluate
    local function verdicts(f)
        local checks, verdict = evaluate(f)
        local out = {}
        for _, check in ipairs(checks) do out[#out + 1] = check.key .. "=" .. check.verdict end
        return table.concat(out, " ") .. " -> " .. verdict
    end
    local f = above()
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=ok -> ok", "above")
    -- The minimum itself meets the minimum: an i5-10600K, a Ryzen 5 5600X, 16 GB, an 8 GB RTX 3060 Laptop GPU (which
    -- reads a little under 8 GiB), an RX 6700 XT.
    f.processor = { name = "Intel(R) Core(TM) i5-10600K CPU @ 4.10GHz", vendor = "GenuineIntel", family = 6, model = 165, cores = 6, threads = 12 }
    f.memory = { installed = 16 * GIB, usable = 15.8 * GIB }
    f.graphics = { { name = "NVIDIA GeForce RTX 3060 Laptop GPU", vendor = NV, dedicated = 7.8 * GIB } }
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=ok -> ok", "the Intel minimum")
    f.processor = { name = "AMD Ryzen 5 5600X 6-Core Processor", vendor = "AuthenticAMD", family = 25, model = 33, cores = 6, threads = 12 }
    f.graphics = { { name = "AMD Radeon RX 6700 XT", vendor = RADEON, dedicated = 12272 * MIB } }
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=ok -> ok", "the AMD minimum")
    -- Just below each.
    f.processor = { name = "AMD Ryzen 5 3600 6-Core Processor", vendor = "AuthenticAMD", family = 23, model = 113, cores = 6, threads = 12 }
    eq(verdicts(f), "windows=ok processor=below memory=ok graphics=ok -> below", "Zen 2")
    f.processor = { name = "AMD Ryzen 3 5300G with Radeon Graphics", vendor = "AuthenticAMD", family = 25, model = 80, cores = 4, threads = 8 }
    eq(verdicts(f), "windows=ok processor=below memory=ok graphics=ok -> below", "four cores")
    f.processor = { name = "Intel(R) Xeon(R) W-2295 CPU @ 3.00GHz", vendor = "GenuineIntel", family = 6, model = 85, cores = 18, threads = 36 }
    eq(verdicts(f), "windows=ok processor=unknown memory=ok graphics=ok -> unknown", "a Xeon")
    f.processor = { name = "Intel(R) Pentium(R) Gold G6400 CPU @ 4.00GHz", vendor = "GenuineIntel", family = 6, model = 165, cores = 2, threads = 4 }
    eq(verdicts(f), "windows=ok processor=below memory=ok graphics=ok -> below", "a Pentium")
    f.processor = above().processor
    f.memory = { installed = 15 * GIB, usable = 14.8 * GIB }
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=ok -> ok", "15 GiB installed")
    f.memory = { installed = 12 * GIB, usable = 11.8 * GIB }
    eq(verdicts(f), "windows=ok processor=ok memory=below graphics=ok -> below", "12 GB")
    -- Without the installed total, the usable memory: 16 GB with 2 GB taken by integrated graphics still meets it.
    f.memory = { installed = 0, usable = 13.9 * GIB }
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=ok -> ok", "usable only")
    f.memory = { installed = 0, usable = 11.9 * GIB }
    eq(verdicts(f), "windows=ok processor=ok memory=below graphics=ok -> below", "usable only, 12 GB")
    f.memory = above().memory
    -- Video memory: a 6 GB RTX 3060 Laptop GPU and an 8 GB RTX 4060 Laptop GPU; the card that meets it among several.
    f.graphics = { { name = "NVIDIA GeForce RTX 3060 Laptop GPU", vendor = NV, dedicated = 5.85 * GIB } }
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=below -> below", "6 GB")
    f.graphics = { { name = "Intel(R) UHD Graphics", vendor = INTEL, dedicated = 128 * MIB },
                   { name = "NVIDIA GeForce RTX 4060 Laptop GPU", vendor = NV, dedicated = 7.7 * GIB } }
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=ok -> ok", "a laptop's two adapters")
    -- An integrated Radeon with 16 GB set aside is still integrated graphics.
    f.graphics = { { name = "AMD Radeon(TM) Graphics", vendor = RADEON, dedicated = 16 * GIB } }
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=below -> below", "integrated")
    f.graphics = {}
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=unknown -> unknown", "no adapter read")
    f.graphics = above().graphics
    f.windows = { major = 10, minor = 0, build = 22000 }
    eq(verdicts(f), "windows=ok processor=ok memory=ok graphics=ok -> ok", "Windows 11's first build")
    f.windows = { major = 10, minor = 0, build = 19045 }
    eq(verdicts(f), "windows=below processor=ok memory=ok graphics=ok -> below", "Windows 10")
    f.windows = { major = 6, minor = 3, build = 9600 }
    local checks = evaluate(f)
    eq(plain(checks[1].have), "Windows 6.3, build 9600", "an older Windows")
    eq(verdicts({}), "windows=unknown processor=unknown memory=unknown graphics=unknown -> unknown", "nothing known")
elseif scenario == "old_module" then
    -- An RTX client module without system(): the loader's report gives the usable memory and the NVIDIA card; Windows
    -- and the processor stay unchecked, so only what the report shows below warns.
    noSystemApi = true
    status = { activation = { memory = { ram_mib = 16000, vram_mib = 12282 },
                              performance_tier = { adapter = "NVIDIA GeForce RTX 3060", dedicated_vram_mib = 12282 } } }
    run()
    local checks, verdict = NativeLoaderRequirements.Checks()
    eq(verdict, "unknown", "verdict")
    eq(plain(checks[3].have), "15.6 GB usable", "memory from the report")
    eq(plain(checks[4].have), "NVIDIA GeForce RTX 3060 with 12 GB of video memory", "card from the report")
    eq(NativeLoaderRequirements.Warning(), false, "a warning without a shortfall")
    eq(badge.count, 1, "the count without a shortfall")
    has(logs[#logs], "facts from the report (this RTX client module does not read the computer)", "start line")
    status.activation.memory.ram_mib = 7900
    run()
    eq(badge.count, 2, "the count with the report's shortfall")
    OpenProblemsPanel()
    local text = tabText(rtxTab(OpenedWindow()))
    has(text, "This computer: 7.7 GB usable", "memory from the report")
    has(text, "Operating system - Could not be checked", "an unchecked part")
    -- A module that cannot read the computer: the same, and why; no report at all: nothing known, no warning.
    noSystemApi, facts, status = false, nil, nil
    run()
    eq(systemCalls > 0, true, "system was not asked")
    eq(select(2, NativeLoaderRequirements.Checks()), "unknown", "nothing known")
    eq(badge.count, 1, "a warning without facts")
    has(table.concat(logs, "\n"), "the RTX client module did not read this computer (system facts are unavailable in this realm)", "why")
elseif scenario == "preview" then
    -- The sample computer below the minimum: counted on the warning sign and shown in the tab until "off", its Dismiss
    -- keeping nothing; afterwards the real state is as it was.
    facts = above()
    run()
    -- A window open before the preview is closed, so the warning sign shows the sample's count.
    OpenProblemsPanel()
    local before = OpenedWindow()
    commands.nativeloader_requirements_preview(nil, nil, {})
    has(logs[#logs], "preview: a sample computer below the minimum, counted on the warning sign", "line")
    eq(before.removed, true, "the open window stayed over the warning sign")
    eq(badge.count, 2, "the sample's count")
    eq(badge.severity, 1, "the sample's severity")
    -- The warning sign opens the window on the sample's warning.
    OpenProblemsPanel()
    local window = OpenedWindow()
    eq(activeName(window), "RTX Remix", "the warning sign during the preview")
    local text, view = tabText(rtxTab(window))
    has(text, "Operating system - Below the minimum", "sample Windows")
    has(text, "This computer: 8 GB installed", "sample memory")
    has(text, "This computer: NVIDIA GeForce GTX 1660 SUPER with 6 GB of video memory", "sample card")
    has(text, "Your hardware is not supported", "the sample's warning")
    -- "dismiss" clicks the sample's Dismiss: off the count, the note in the open tab, no cookie.
    commands.nativeloader_requirements_preview(nil, nil, { "dismiss" })
    has(logs[#logs], "preview: the sample's warning dismissed", "dismiss line")
    eq(cookies["nativeloader.requirements-notice"], nil, "a sample's Dismiss was kept")
    eq(badge.count, 1, "the count after the sample's Dismiss")
    eq(rtxTab(window).Tab.Image.material, "icon16/monitor.png", "the sample's icon after Dismiss")
    has(tabText(rtxTab(window)), "You dismissed this warning", "the sample's dismissed note")
    eq(tabButton(view).text, "Show the warning again", "the sample's button after Dismiss")
    -- Its button brings the sample's warning back.
    tabButton(view).DoClick()
    eq(badge.count, 2, "the sample's warning shown again")
    eq(cookies["nativeloader.requirements-notice"], nil, "a sample's Show the warning again was kept")
    commands.nativeloader_requirements_preview(nil, nil, { "off" })
    has(logs[#logs], "preview: preview ended", "off line")
    eq(badge.count, 1, "the count after the preview")
    eq(select(2, NativeLoaderRequirements.Checks()), "ok", "the real verdict after the sample")
    OpenProblemsPanel()
    eq(activeName(OpenedWindow()), "#problems.problems", "the warning sign after the preview")
    has(tabText(rtxTab(OpenedWindow())), "This computer meets the minimum specification.", "the real tab")
    commands.nativeloader_requirements_preview(nil, nil, { "dismiss" })
    has(logs[#logs], "preview: no sample to dismiss", "dismiss without a sample")
elseif scenario == "translations" then
    -- The player's language from the companion's catalog: the parts, the warning, the button; GMod's own words stay
    -- GMod's.
    convars.gmod_language = "ja"
    catalogSource = 'return { ja = { ["This computer is below the minimum specification for RTX Remix"] = "JA-TITLE", ' ..
        '["Memory"] = "JA-MEM", ["Below the minimum"] = "JA-BELOW", ["%s installed"] = "JA-INST %s", ' ..
        '["%s GB"] = "%s JA-GB", ["Dismiss"] = "JA-DISMISS" } }'
    facts = belowAll()
    run()
    OpenProblemsPanel()
    local text, view = tabText(rtxTab(OpenedWindow()))
    has(text, "JA-TITLE", "title")
    has(text, "JA-MEM - JA-BELOW", "a translated part")
    has(text, "JA-INST 8 JA-GB", "a translated value with its unit")
    eq(tabButton(view).text, "JA-DISMISS", "button")
    has(text, "Your hardware is not supported", "untranslated text stays English")
    has(text, "- Your GPU does not support Pixel Shaders 1.4.", "GMod's own words")
elseif scenario == "texture_detail" then
    -- ADR 0425: an RTX start raises GMod's Texture detail (mat_picmip) to High for the session when it is below High,
    -- through the menu realm's RunConsoleCommand; the RTX Remix tab says so in one line and nothing is counted. Very
    -- High (-1) and High (0) are left alone. Where it could not raise it, or the player chose a lower level, the tab
    -- warns: first, counted on the warning sign, with its own Dismiss. GMod's own Problems tab says nothing about it.
    facts = above()
    local NAMES = { [-1] = "Very High", [0] = "High", [1] = "Medium", [2] = "Low", [3] = "Low" }
    local KEYS = { [1] = "medium", [2] = "low", [3] = "low" }
    local RAISED = "RTX Remix set Texture detail to High for this session; your saved setting is unchanged."
    local function picmipCalls()
        local n = 0
        for _, call in ipairs(consoleCalls) do if call[1] == "mat_picmip" then n = n + 1 end end
        return n
    end
    -- 1. Each level at a start whose command the game runs at once.
    for _, level in ipairs({ -1, 0, 1, 2, 3 }) do
        local raised, at = level > 0, " at mat_picmip " .. level
        numbers.mat_picmip, cookies, consoleCalls = level, {}, {}
        run()
        eq(picmipCalls(), raised and 1 or 0, "mat_picmip commands" .. at)
        if raised then
            eq(consoleCalls[1][2], "0", "the raise's value" .. at)
            eq(numbers.mat_picmip, 0, "the level after the raise" .. at)
        end
        local texture = NativeLoaderRequirements.TextureDetail()
        eq(texture.verdict, "ok", "the verdict" .. at)
        eq(texture.raise, raised and "applied" or "none", "the raise" .. at)
        eq(texture.raised, raised and KEYS[level] or nil, "the saved level held" .. at)
        eq(NativeLoaderRequirements.Warnings(), 0, "the warnings" .. at)
        eq(badge.count, 1, "the warning sign's count" .. at)
        eq(badge.severity, 0, "the warning sign's severity" .. at)
        has(logs[#logs], raised and string.format("texture detail mat_picmip 0 (High), raised from %d (%s) for this session, no warning", level, NAMES[level])
            or string.format("texture detail mat_picmip %d (%s), no warning", level, NAMES[level]), "start line" .. at)
        has(logs[#logs], "GMod's problems: screen_res", "GMod's own problems" .. at)
        eq(Problems.mat_picmip, nil, "a GMod problem" .. at)
        eq(popup(), nil, "a card" .. at)
        OpenProblemsPanel()
        local window = OpenedWindow()
        eq(activeName(window), "#problems.problems", "the tab the warning sign opens" .. at)
        local sheet = rtxTab(window)
        eq(sheet.Tab.Image.material, "icon16/monitor.png", "the tab's icon" .. at)
        local text, view = tabText(sheet)
        eq(textureButton(view).visible, false, "a Texture detail button" .. at)
        if raised then
            has(text, "Texture detail " .. RAISED, "the group and the raised line" .. at)
            eq(text:find("Texture detail", 1, true) < text:find("Minimum specification", 1, true), true, "the line comes first" .. at)
            hasnt(text, "Texture detail is set to", "a warning with the raise" .. at)
        else
            hasnt(text, "Texture detail", "a Texture detail group" .. at)
        end
    end
    -- 2. The game runs a command on its next frame: until then nothing is counted, then the one-second check says it
    -- was raised.
    numbers.mat_picmip, cookies, consoleCalls, holdCommands = 1, {}, {}, true
    run()
    eq(NativeLoaderRequirements.TextureDetail().raise, "pending", "a raise under way")
    eq(badge.count, 1, "the count while it is raised")
    has(logs[#logs], "texture detail mat_picmip 1 (Medium), being raised to High for this session, no warning", "start line while it is raised")
    flushCommands()
    timers.NativeLoaderTextureDetail.fn()
    has(logs[#logs], "texture detail mat_picmip 0 (High), raised from 1 (Medium) for this session, no warning", "the raise's line")
    eq(badge.count, 1, "the count after the raise")
    -- 3. A command the game never runs: after three seconds the raise counts as failed and the tab warns, with Dismiss.
    numbers.mat_picmip, cookies, consoleCalls = 1, {}, {}
    run()
    clockNow = clockNow + 2
    timers.NativeLoaderTextureDetail.fn()
    eq(badge.count, 1, "the count before three seconds")
    clockNow = clockNow + 1.5
    timers.NativeLoaderTextureDetail.fn()
    has(logs[#logs], "texture detail mat_picmip 1 (Medium), could not be raised to High, warning on the warning sign", "the failed raise's line")
    eq(badge.count, 2, "the count after a failed raise")
    eq(badge.severity, 1, "the severity after a failed raise")
    holdCommands, pendingCommands = false, {}
    OpenProblemsPanel()
    local window = OpenedWindow()
    eq(activeName(window), "RTX Remix", "the warning sign after a failed raise")
    local sheet = rtxTab(window)
    eq(sheet.Tab.Image.material, "icon16/error.png", "the icon after a failed raise")
    local text, view = tabText(sheet)
    has(text, "Texture detail Texture detail is set to Medium", "the warning's group and heading")
    has(text, "Below High, the game loads its textures at a smaller size, so RTX materials and the PBR of maps no longer match them.", "what breaks")
    has(text, "Set Options > Video > Advanced... > Texture detail to High or Very High, then load the map again.", "where to change it")
    hasnt(text, RAISED, "the raised line after a failure")
    eq(textureButton(view).visible, true, "no Dismiss button")
    eq(textureButton(view).text, "Dismiss", "the button")
    eq(tabButton(view).visible, false, "the minimum specification's button")
    -- Dismiss: off the count, the note and Show the warning again; kept for Medium.
    textureButton(view).DoClick()
    eq(cookies["nativeloader.texture-detail-notice"], "dismissed:medium", "the choice")
    eq(cookies["nativeloader.requirements-notice"], nil, "the minimum specification's choice")
    eq(badge.count, 1, "the count after Dismiss")
    eq(sheet.Tab.Image.material, "icon16/monitor.png", "the icon after Dismiss")
    text = tabText(sheet)
    has(text, "Texture detail is set to Medium", "the heading after Dismiss")
    has(text, "You dismissed this warning: the main menu's warning sign no longer counts it.", "the dismissed note")
    hasnt(text, "Set Options > Video", "the advice after Dismiss")
    eq(textureButton(view).text, "Show the warning again", "the button after Dismiss")
    textureButton(view).DoClick()
    eq(cookies["nativeloader.texture-detail-notice"], "", "shown again")
    eq(badge.count, 2, "the count after Show the warning again")
    -- 4. A menu without RunConsoleCommand: the warning at once.
    noConsoleCommand = true
    numbers.mat_picmip, cookies, consoleCalls = 2, {}, {}
    run()
    eq(NativeLoaderRequirements.TextureDetail().raise, "failed", "no command to raise it with")
    eq(badge.count, 2, "the count without the command")
    has(logs[#logs], "texture detail mat_picmip 2 (Low), could not be raised to High, warning on the warning sign", "start line without the command")
    OpenProblemsPanel()
    has(tabText(rtxTab(OpenedWindow())), "Texture detail is set to Low", "the warning for Low")
    noConsoleCommand = false
    -- 5. The player lowers it again in the game's options after the raise: their choice. Never raised again; the tab
    -- warns; the level is kept for later starts, which then do not raise it either.
    numbers.mat_picmip, cookies, consoleCalls = 1, {}, {}
    run()
    OpenProblemsPanel()
    sheet = rtxTab(OpenedWindow())
    text, view = tabText(sheet)
    has(text, RAISED, "the raised line before the player's change")
    numbers.mat_picmip = 2
    timers.NativeLoaderTextureDetail.fn()
    has(logs[#logs], "texture detail mat_picmip 2 (Low), changed by the player after the raise, warning on the warning sign", "the change's line")
    eq(picmipCalls(), 1, "a second raise")
    eq(cookies["nativeloader.texture-detail-kept"], "2", "the player's level kept")
    eq(badge.count, 2, "the count after the player's change")
    eq(sheet.Tab.Image.material, "icon16/error.png", "the icon after the player's change")
    text = tabText(sheet)
    has(text, "Texture detail is set to Low", "the open tab after the player's change")
    hasnt(text, RAISED, "the raised line after the player's change")
    local lines = #logs
    timers.NativeLoaderTextureDetail.fn()
    eq(#logs, lines, "a line without a change")
    eq(picmipCalls(), 1, "a raise on a later check")
    consoleCalls = {}
    run()
    eq(picmipCalls(), 0, "a kept level raised")
    eq(NativeLoaderRequirements.TextureDetail().raise, "kept", "the kept level")
    eq(badge.count, 2, "the count with a kept level")
    has(logs[#logs], "texture detail mat_picmip 2 (Low), kept at the player's choice, warning on the warning sign", "start line with a kept level")
    -- Another level below High is raised; the reset command forgets the kept level.
    numbers.mat_picmip, consoleCalls = 1, {}
    run()
    eq(picmipCalls(), 1, "a level other than the kept one")
    commands.nativeloader_requirements_reset()
    eq(cookies["nativeloader.texture-detail-kept"], "", "the reset of the kept level")
    numbers.mat_picmip, consoleCalls = 2, {}
    run()
    eq(picmipCalls(), 1, "raised after the reset")
    -- 6. The player sets Very High after the raise: no warning, no line, nothing kept. Then Medium in the same session:
    -- kept; then High again: their latest choice is not below High, so nothing is kept and the next start raises.
    numbers.mat_picmip, cookies, consoleCalls = 1, {}, {}
    run()
    numbers.mat_picmip = -1
    timers.NativeLoaderTextureDetail.fn()
    eq(NativeLoaderRequirements.TextureDetail().raise, "changed", "Very High after the raise")
    eq(badge.count, 1, "the count at Very High")
    eq(cookies["nativeloader.texture-detail-kept"], nil, "Very High kept")
    OpenProblemsPanel()
    hasnt(tabText(rtxTab(OpenedWindow())), "Texture detail", "the group at Very High")
    numbers.mat_picmip = 1
    timers.NativeLoaderTextureDetail.fn()
    eq(cookies["nativeloader.texture-detail-kept"], "1", "Medium after Very High kept")
    eq(badge.count, 2, "the count at Medium after Very High")
    numbers.mat_picmip = 0
    timers.NativeLoaderTextureDetail.fn()
    eq(cookies["nativeloader.texture-detail-kept"], "", "the kept level after High again")
    eq(badge.count, 1, "the count at High again")
    numbers.mat_picmip, consoleCalls = 1, {}
    run()
    eq(picmipCalls(), 1, "raised after the player's High")
    -- 7. Both warnings at once, each with its own button, the Texture detail's above: each Dismiss takes its own off.
    noConsoleCommand = true
    facts = belowAll()
    numbers.mat_picmip, cookies, consoleCalls = 1, {}, {}
    run()
    eq(NativeLoaderRequirements.Warnings(), 2, "both warnings")
    eq(badge.count, 3, "GMod's one and both warnings")
    OpenProblemsPanel()
    window = OpenedWindow()
    eq(activeName(window), "RTX Remix", "the warning sign with both")
    sheet = rtxTab(window)
    text, view = tabText(sheet)
    has(text, "This computer is below the minimum specification for RTX Remix", "the minimum specification's warning")
    has(text, "Texture detail is set to Medium", "the Texture detail warning")
    eq(tabButton(view).visible and textureButton(view).visible, true, "both buttons")
    eq(textureButton(view).y < tabButton(view).y, true, "the Texture detail's button first")
    tabButton(view).DoClick()
    eq(badge.count, 2, "the count after the minimum specification's Dismiss")
    eq(sheet.Tab.Image.material, "icon16/error.png", "the icon with the Texture detail warning on")
    eq(cookies["nativeloader.texture-detail-notice"], nil, "the Texture detail's choice")
    textureButton(view).DoClick()
    eq(badge.count, 1, "the count after both")
    eq(sheet.Tab.Image.material, "icon16/monitor.png", "the icon after both")
    -- 8. In the player's language; GMod's own option names are the translators'.
    facts = above()
    convars.gmod_language = "ja"
    catalogSource = 'return { ja = { ["Texture detail"] = "JA-TD", ["Texture detail is set to Medium"] = "JA-MEDIUM", ' ..
        '["Dismiss"] = "JA-DISMISS", ["' .. RAISED .. '"] = "JA-RAISED" } }'
    numbers.mat_picmip, cookies, consoleCalls = 1, {}, {}
    run()
    eq(numbers.mat_picmip, 1, "raised without the command")
    OpenProblemsPanel()
    text, view = tabText(rtxTab(OpenedWindow()))
    has(text, "JA-TD JA-MEDIUM", "the translated group and heading")
    eq(textureButton(view).text, "JA-DISMISS", "the translated button")
    has(text, "Below High, the game loads", "an untranslated text stays English")
    noConsoleCommand = false
    numbers.mat_picmip, cookies = 1, {}
    run()
    OpenProblemsPanel()
    has(tabText(rtxTab(OpenedWindow())), "JA-TD JA-RAISED", "the translated raised line")
    convars.gmod_language, catalogSource = "en", nil
    -- 9. GMod's own Problems tab on request with the warning on; a preview's sample leaves the Texture detail as it is;
    -- an unreadable value counts as High and is not raised.
    noConsoleCommand = true
    numbers.mat_picmip, cookies = 1, {}
    run()
    commands.nativeloader_requirements_open(nil, nil, { "gmod" })
    has(logs[#logs], "the Problems window opened on GMod's own Problems tab", "open gmod")
    eq(activeName(OpenedWindow()), "#problems.problems", "GMod's own tab")
    commands.nativeloader_requirements_open(nil, nil, { "problems" })
    eq(activeName(OpenedWindow()), "RTX Remix", "as the warning sign opens it")
    commands.nativeloader_requirements_preview(nil, nil, {})
    eq(badge.count, 3, "the sample and the Texture detail")
    commands.nativeloader_requirements_preview(nil, nil, { "off" })
    eq(badge.count, 2, "the Texture detail after the preview")
    noConsoleCommand = false
    numbers.mat_picmip, consoleCalls = "not a number", {}
    run()
    eq(NativeLoaderRequirements.TextureDetail().verdict, "ok", "an unreadable value")
    eq(picmipCalls(), 0, "an unreadable value raised")
elseif scenario == "outside" then
    -- Outside the menu realm nothing runs; GMod's warnings and count stay as they are.
    facts = belowAll()
    run(false)
    eq(NativeLoaderRequirements, nil, "ran outside the menu")
    eq(badge.count, 9, "the count outside the menu")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
