-- The Motion importer tab and the Character Motion Importer's builders under mocked Derma.
-- luajit motion_tab_harness.lua <scenario> <companion tab file> <add-on lua/mmd_vmd_npc folder>
-- Scenarios: late, unavailable, windows, shared, fallback, broken, scale, guiscaler, translations, quiet, tool_list,
-- timeline, debug_windows, debug_tags, dance_music, music_resync, own_music, debug_replay, actor_tags.
-- Prints PASS <scenario>.
local scenario, tabFile, addonDir = arg[1], arg[2], arg[3]
assert(scenario and tabFile and addonDir, "usage: motion_tab_harness.lua <scenario> <tab> <addon dir>")

local function noop() end
local function fail(message) error(message, 2) end
local function equal(actual, expected, what)
    if actual ~= expected then fail((what or "value") .. ": " .. tostring(actual) .. " ~= " .. tostring(expected)) end
end

-- Anything the code reads that this file does not mock: a callable, indexable nothing.
local STUB = newproxy(true)
do
    local mt = getmetatable(STUB)
    mt.__index = function() return STUB end
    mt.__call = function() return STUB end
    mt.__tostring = function() return "<stub>" end
    mt.__concat = function(a, b) return tostring(a) .. tostring(b) end
    for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm" }) do
        mt[op] = function() return 0 end
    end
    mt.__lt = function() return false end
    mt.__le = function() return false end
    mt.__len = function() return 0 end
end
local ABSENT = { MMDVMDNPC = true, mmdhl = true, g_SpawnMenu = true, NATIVELOADER_I18N = true }
setmetatable(_G, { __index = function(_, name)
    if ABSENT[name] or type(name) ~= "string" then return nil end
    -- GMod's numeric enums (IN_ATTACK, NOTIFY_HINT, TEXT_ALIGN_CENTER, ...).
    if name:match("^[A-Z][A-Z0-9_]*$") then return 0 end
    return STUB
end })

CLIENT, SERVER = true, false
NODOCK, FILL, LEFT, RIGHT, TOP, BOTTOM = 0, 1, 2, 3, 4, 5
function isstring(v) return type(v) == "string" end
function isfunction(v) return type(v) == "function" end
function istable(v) return type(v) == "table" end
function isnumber(v) return type(v) == "number" end
function isbool(v) return type(v) == "boolean" end
function tobool(v) return v ~= nil and v ~= false and v ~= 0 and v ~= "0" and v ~= "false" end
function IsValid(v) return type(v) == "table" and rawget(v, "valid") ~= false end
function Color(r, g, b, a) return { r = r, g = g, b = b, a = a or 255 } end
color_white = Color(255, 255, 255)
function ScrW() return 1920 end
function ScrH() return 1080 end
function SysTime() return os.clock() end
function RealTime() return os.clock() end
function CurTime() return os.clock() end
function Vector(x, y, z) return { x = x or 0, y = y or 0, z = z or 0 } end
function Angle(p, y, r) return { p = p or 0, y = y or 0, r = r or 0 } end
function string.Trim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
function math.Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function table.Copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end

local convars = { gmod_language = "en" }
local function convar(name)
    return {
        GetString = function() return tostring(convars[name] or "") end,
        GetFloat = function() return tonumber(convars[name]) or 0 end,
        GetInt = function() return math.floor(tonumber(convars[name]) or 0) end,
        GetBool = function() return tobool(convars[name]) end,
    }
end
function CreateClientConVar(name, default)
    if convars[name] == nil then convars[name] = default end
    return convar(name)
end
CreateConVar = CreateClientConVar
function GetConVar(name) return convar(name) end
function convar_set(name, value) convars[name] = value end
local ran, commands = {}, {}
function RunConsoleCommand(name, ...) ran[#ran + 1] = { name, ... } end
concommand = { Add = function(name, fn) commands[name] = fn end }
local callbacks = {}
cvars = { AddChangeCallback = function(name, fn, id) callbacks[name .. "/" .. tostring(id)] = fn end }
local store = {}
cookie = {
    GetString = function(name, default) return store[name] or default end,
    GetNumber = function(name, default) return tonumber(store[name]) or default end,
    Set = function(name, value) store[name] = tostring(value) end,
}
file = { Read = function() return nil end, Exists = function() return false end, Write = noop, Append = noop,
    CreateDir = noop, Delete = noop, Size = function() return -1 end, Find = function() return {}, {} end }
util = { JSONToTable = function() return nil end, TableToJSON = function() return "{}" end,
    SHA1 = function() return "" end, CRC = function(s) return tostring(#tostring(s)) end }
local sent = {}
-- What the add-on receives: its handlers, and the values a message carries, read in order.
local receivers, reads = {}, {}
net = setmetatable({ Start = function(name) sent[#sent + 1] = name end, SendToServer = noop,
    Receive = function(name, fn) receivers[name] = fn end },
    { __index = function(_, key)
        if type(key) == "string" and key:sub(1, 4) == "Read" then return function() return table.remove(reads, 1) end end
        return noop
    end })
local function receive(name, ...)
    reads = { ... }
    assert(receivers[name], "no handler for " .. name)(#reads)
    reads = {}
end
local function sent_count(name)
    local n = 0
    for _, s in ipairs(sent) do if s == name then n = n + 1 end end
    return n
end
surface = { CreateFont = noop, SetFont = noop, SetDrawColor = noop, DrawRect = noop, PlaySound = noop,
    GetTextSize = function(text) return #tostring(text or "") * 7, 14 end }
draw = { RoundedBox = noop, SimpleText = noop }
notification = { AddLegacy = noop }
local timers = {}
timer = { Simple = function(_, fn) timers[#timers + 1] = fn end, Create = noop, Remove = noop }
local function flush_timers()
    while #timers > 0 do table.remove(timers, 1)() end
end
local phrases = {}
language = { Add = function(key, value) phrases[key] = value end }

-- GMod's hook library: a non-string identifier is passed first, and dropped once invalid.
local hooks = {}
hook = {
    Add = function(name, id, fn) hooks[name] = hooks[name] or {} hooks[name][id] = fn end,
    Remove = function(name, id) if hooks[name] then hooks[name][id] = nil end end,
    Run = function(name, ...)
        local snapshot = {}
        for id, fn in pairs(hooks[name] or {}) do snapshot[id] = fn end
        for id, fn in pairs(snapshot) do
            if isstring(id) then fn(...)
            elseif IsValid(id) then fn(id, ...)
            else hooks[name][id] = nil end
        end
    end,
}

-- Derma: panels remember what was set on them; unknown methods do nothing.
local Panel = {}
local created = {}
local function method_or_noop(self, key)
    local value = Panel[key]
    if value ~= nil then return value end
    if type(key) == "string" and key:match("^[A-Z]") then return noop end
    return nil
end
local Meta = { __index = method_or_noop }
local serial = 0
local function new_panel(class, parent)
    serial = serial + 1
    local p = setmetatable({ class = class, children = {}, serial = serial, zpos = 0, dock = NODOCK,
        visible = true, enabled = true, tall = 24, wide = 64, text = "" }, Meta)
    created[#created + 1] = p
    if class == "DCheckBoxLabel" or class == "DNumSlider" then
        p.Label = new_panel("DLabel", p)
        if class == "DNumSlider" then p.Slider = new_panel("DSlider", p) end
    end
    if class == "DListView" then p.Columns, p.lines = {}, {} end
    if class == "DComboBox" then p.choices = {} end
    if parent then p:SetParent(parent) end
    return p
end
vgui = { Create = function(class, parent) return new_panel(class, parent) end }

function Panel:SetParent(parent)
    local old = rawget(self, "parent")
    if old then
        for i, child in ipairs(old.children) do if child == self then table.remove(old.children, i) break end end
    end
    self.parent = parent
    if parent then parent.children[#parent.children + 1] = self end
end
function Panel:GetParent() return rawget(self, "parent") end
function Panel:GetChildren() local copy = {} for i, c in ipairs(self.children) do copy[i] = c end return copy end
function Panel:Add(what)
    if isstring(what) then return new_panel(what, self) end
    what:SetParent(self)
    return what
end
function Panel:Remove()
    if rawget(self, "valid") == false then return end
    self.valid = false
    for _, child in ipairs(self:GetChildren()) do child:Remove() end
    local onRemove = rawget(self, "OnRemove")
    if onRemove then onRemove(self) end
    self:SetParent(nil)
end
function Panel:Close() self:Remove() end
function Panel:GetCanvas() return self end
function Panel:Dock(side) self.dock = side end
function Panel:SetZPos(z) self.zpos = z end
-- Derma reorders the children; here the panel's place in the creation order moves right after the other's.
function Panel:MoveToAfter(other) self.serial = other.serial + 0.5 end
function Panel:DockMargin(l, t, r, b) self.margin = { l, t, r, b } end
function Panel:GetDockMargin() local m = rawget(self, "margin") or { 0, 0, 0, 0 } return m[1], m[2], m[3], m[4] end
function Panel:DockPadding(l, t, r, b) self.padding = { l, t, r, b } end
function Panel:GetDockPadding() local m = rawget(self, "padding") or { 0, 0, 0, 0 } return m[1], m[2], m[3], m[4] end
function Panel:SetTall(h) self.tall = h end
function Panel:GetTall() return self.tall end
function Panel:SetWide(w) self.wide = w end
function Panel:GetWide() return self.wide end
function Panel:SetSize(w, h) self.wide, self.tall = w, h end
function Panel:SetVisible(v) self.visible = v and true or false end
function Panel:IsVisible() return self.visible end
function Panel:SetEnabled(v) self.enabled = v and true or false end
function Panel:IsEnabled() return self.enabled end
function Panel:IsHovered() return false end
function Panel:SetText(text)
    self.text = tostring(text)
    if self.class == "DTextEntry" then self.value = self.text end
    if self.class == "DCheckBoxLabel" or self.class == "DNumSlider" then self.Label.text = self.text end
end
function Panel:GetText() return self.text end
function Panel:SetFont(font) self.font = font end
function Panel:GetFont() return rawget(self, "font") end
function Panel:SetTextColor(color) self.color = color end
function Panel:SetTooltip(text) self.tooltip = text end
function Panel:SetImage(path) self.image = path end
function Panel:SetPlaceholderText(text) self.placeholder = text end
function Panel:SetValue(value)
    if self.class == "DCheckBoxLabel" then
        self.checked = tobool(value)
        if rawget(self, "OnChange") then self:OnChange(self.checked) end
        return
    end
    if self.class == "DComboBox" then self.text = tostring(value) return end
    self.value = value
    if self.class == "DNumSlider" and rawget(self, "OnValueChanged") then self:OnValueChanged(value) end
end
function Panel:GetValue() if self.class == "DTextEntry" then return rawget(self, "value") or "" end return rawget(self, "value") end
function Panel:SetChecked(v) self.checked = v and true or false end
function Panel:GetChecked() return rawget(self, "checked") == true end
function Panel:SetFraction(v) self.fraction = v end
function Panel:SetConVar(name) self.convar = name end
function Panel:AddChoice(text, data) self.choices[#self.choices + 1] = { text, data } end
function Panel:IsMenuOpen() return false end
function Panel:AddColumn(title)
    local column = new_panel("DListView_Column", self)
    column.text = title
    self.Columns[#self.Columns + 1] = column
    return column
end
function Panel:AddLine(...)
    local line = new_panel("DListView_Line", self)
    line.Columns = {}
    for i = 1, select("#", ...) do
        local cell = new_panel("DListViewLabel", line)
        cell.text = tostring((select(i, ...)))
        line.Columns[i] = cell
    end
    self.lines[#self.lines + 1] = line
    return line
end
function Panel:Clear()
    if self.class == "DListView" then
        for _, line in ipairs(self.lines) do line:Remove() end
        self.lines = {}
    elseif self.class == "DComboBox" then
        self.choices = {}
    else
        for _, child in ipairs(self:GetChildren()) do child:Remove() end
    end
end
function Panel:GetLines() return self.lines end
function Panel:GetColumnText(i) local cell = self.Columns and self.Columns[i] return cell and cell.text or "" end
function Panel:SetColumnText(i, text) local cell = self.Columns and self.Columns[i] if cell then cell.text = tostring(text) end end
function Panel:IsLineSelected() return rawget(self, "selected") == true end
function Panel:GetSelected() return {} end
function Panel:GetSelectedLine() return nil end
function Panel:SelectItem(line)
    for _, other in ipairs(rawget(self, "lines") or {}) do other.selected = false end
    if line then line.selected = true end
    self.selectedLine = line
    if rawget(self, "OnRowSelected") then self:OnRowSelected(1, line) end
end

-- Helpers over the mocked tree.
local function walk(panel, visit)
    visit(panel)
    for _, child in ipairs(panel.children) do walk(child, visit) end
end
local function find_all(panel, test)
    local found = {}
    walk(panel, function(p) if rawget(p, "valid") ~= false and test(p) then found[#found + 1] = p end end)
    return found
end
local function by_text(panel, text, class)
    for _, p in ipairs(find_all(panel, function(p) return p.text == text and (not class or p.class == class) end)) do
        return p
    end
    fail("no " .. (class or "panel") .. " with text " .. tostring(text))
end
local function has_text(panel, text)
    return #find_all(panel, function(p) return p.text == text end) > 0
end
local function created_of(class)
    local found = {}
    for _, p in ipairs(created) do
        if p.class == class and rawget(p, "valid") ~= false then found[#found + 1] = p end
    end
    return found
end
local function shown(panel)
    local p = panel
    while p do
        if p.visible == false or rawget(p, "valid") == false then return false end
        p = rawget(p, "parent")
    end
    return true
end
local function inside(panel, ancestor)
    local p = rawget(panel, "parent")
    while p do if p == ancestor then return true end p = rawget(p, "parent") end
    return false
end
-- Docked children in the order Derma lays them out (ZPos, then creation).
local function flow(panel, side)
    local list = {}
    for _, child in ipairs(panel.children) do
        if child.visible and (side == nil or child.dock == side) then list[#list + 1] = child end
    end
    table.sort(list, function(a, b) if a.zpos ~= b.zpos then return a.zpos < b.zpos end return a.serial < b.serial end)
    return list
end
-- The texts of a stacked column, top to bottom, through each child's labels.
local function column_texts(panel)
    local texts = {}
    for _, child in ipairs(flow(panel, TOP)) do
        walk(child, function(p)
            if (p.class == "DLabel" or p.class == "DButton") and p.text ~= "" then texts[#texts + 1] = p.text end
        end)
    end
    return texts
end
local function before(texts, first, second)
    local a, b
    for i, t in ipairs(texts) do
        if t == first and not a then a = i end
        if t == second and not b then b = i end
    end
    assert(a and b, "missing " .. tostring(a and second or first))
    assert(a < b, first .. " should come before " .. second)
end

-- The add-on: its catalogs and lookups from sh_core.lua, then the client files the tab uses.
local function load_addon(withBuilders)
    MMDVMDNPC = { DataRoot = "mmd_vmd_npc", MotionRoot = "mmd_vmd_npc/motions", CacheExtension = ".json",
        CategoryUserImport = "__user_import", CategoryAddonOther = "__addon_other", MotionDetailsOrdered = {} }
    local f = assert(io.open(addonDir .. "/sh_core.lua", "rb"))
    local text = f:read("*a")
    f:close()
    local first = assert(text:find("MMDVMDNPC.I18N = MMDVMDNPC.I18N or {}", 1, true))
    local last = assert(text:find("\nif CLIENT then", text:find("function MMDVMDNPC.CategoryDisplayName", first, true), true))
    -- ADR 0418: the phrases are one file a language (mmd_vmd_npc/i18n/), which sh_core.lua includes in their place.
    include = function(path) return dofile(addonDir .. "/" .. assert(path:match("^mmd_vmd_npc/(.+)$"), path)) end
    assert(loadstring(text:sub(first, last), "@sh_core.lua"))()
    include = function() return nil end
    -- The dances' music (ADR 0433, ADR 0434), included by the autorun before the menu.
    dofile(addonDir .. "/cl_music.lua")
    dofile(addonDir .. "/cl_menu.lua")
    dofile(addonDir .. "/cl_import_data.lua")
    dofile(addonDir .. "/cl_import_bake.lua")
    dofile(addonDir .. "/cl_importer.lua")
    assert(isfunction(MMDVMDNPC.BuildMotionManager) and isfunction(MMDVMDNPC.BuildMotionImporter), "builders")
    assert(isfunction(MMDVMDNPC.OpenMotionManager) and isfunction(MMDVMDNPC.OpenMotionImporter), "windows")
    if not withBuilders then
        MMDVMDNPC.BuildMotionManager, MMDVMDNPC.BuildMotionImporter = nil, nil
    end
end

local translated = false
local function load_tab()
    local tabs = {}
    spawnmenu = {
        AddCreationTab = function(name, build, icon, order, tooltip) tabs[name] = { Function = build, Icon = icon, Order = order, Tooltip = tooltip } end,
        GetCreationTabs = function() return tabs end,
    }
    include = function(path)
        if path == "nativeloader/i18n.lua" then
            return { L = function(text) return translated and ("translated:" .. text) or text end }
        end
    end
    dofile(tabFile)
    local tab = assert(tabs["#nativeloader.motion_importer"], "tab registered")
    return tab
end

local function file_access(available)
    local picks = {}
    mmdhl = { FileAccess = {
        IsAvailable = function() if available() then return true end return false, "turned off", "disabled" end,
        Pick = function(request, done) picks[#picks + 1] = { request = request, done = done } end,
        Read = noop, Release = noop, OpenManager = noop,
    } }
    return picks
end

local function spawnmenu_window()
    local closed = 0
    g_SpawnMenu = setmetatable({ Close = function() closed = closed + 1 end }, Meta)
    return function() return closed end
end

-- The motion details as the server streams them (one chunk): {id, built} per motion.
local function details(entries)
    local args = { true, true, #entries }
    for _, entry in ipairs(entries) do
        for _, value in ipairs({ entry[1], entry[1], 30, 0, 29, 30, 1.0, 10, 2, 1700000000, "src.vmd", "", "", false,
            entry[2] == true, false, false, "", "", "", "", "", "" }) do
            args[#args + 1] = value
        end
    end
    receive("mmdvmd_motion_details_response", unpack(args))
end

-- One-shot timers by name (the coalesced list refresh, the timeline's request), run by flush_named.
local named = {}
local function named_timers()
    timer.Create = function(name, _, reps, fn) if reps == 1 then named[name] = fn end end
    timer.Exists = function(name) return named[name] ~= nil end
end
local function flush_named()
    local due = named
    named = {}
    for _, fn in pairs(due) do fn() end
end

if scenario == "late" then
    -- The tab is built before the add-on loads; it waits, then fills itself.
    local tab = load_tab()
    local panel = tab.Function()
    panel:Think()
    assert(not IsValid(rawget(panel, "Workspace")), "nothing to build yet")
    assert(has_text(panel, "Import VMD files and manage your motion library and playback."), "summary while waiting")
    local picks = file_access(function() return true end)
    load_addon(true)
    panel:Think()
    local workspace = rawget(panel, "Workspace")
    assert(IsValid(workspace), "workspace after the add-on loaded")
    assert(not IsValid(rawget(panel, "Summary")), "summary replaced")
    local closedCount = spawnmenu_window()

    -- Top bar: the two sections on the left, Open in window on the right.
    local header = workspace.Header
    local sections = flow(header, LEFT)
    equal(#sections, 2, "section buttons")
    equal(sections[1].text, "Import MMD Motion", "first section")
    equal(sections[2].text, "Motion Manager", "second section")
    equal(sections[1].Selected, true, "importer shown first")
    local openWindow = flow(header, RIGHT)[1]
    equal(openWindow.text, "Open in window", "window action")
    assert(openWindow.enabled, "window action enabled")

    -- The importer fills the tab: inputs on the left, the bake side on the right.
    local importer = workspace.Pages.import
    assert(IsValid(importer) and shown(importer), "importer shown")
    local body = flow(importer, FILL)[1]
    local inputs = flow(body, LEFT)[1]
    local side = flow(body, FILL)[1]
    equal(inputs.class, "DScrollPanel", "inputs scroll")
    local left, right = column_texts(inputs), column_texts(side)
    -- The desktop importer's order: body, music, camera, offset, metadata, face/flex.
    for _, pair in ipairs({
        { "Body Motion VMD", "Music File" }, { "Music File", "Camera VMD" },
        { "Camera VMD", "Audio offset (seconds)" }, { "Audio offset (seconds)", "Motion Metadata" },
        { "Motion Metadata", "Face/Flex VMDs (if they are stored in separate VMDs from the body motion)" },
    }) do before(left, pair[1], pair[2]) end
    for _, field in ipairs({ "Category", "Display Name", "English Name", "Artist", "Language", "Link", "Motion Artist" }) do
        assert(has_text(inputs, field), "metadata field " .. field)
    end
    assert(has_text(inputs, "Add Face/Flex Motions") and has_text(inputs, "Remove Selected Flex"), "flex actions")
    -- Then the bake, its options, the progress and the log.
    before(right, "Bake Motion and Import", "Bake Options")
    before(right, "Bake Options", "Disable foot IK (motion baked without IK)")
    before(right, "Unify ground height (cancel stage placement)", "Import Log and Output")
    assert(#find_all(side, function(p) return p.class == "DProgress" end) == 1, "progress bar")
    local log = flow(side, FILL)[1]
    assert(log.class == "DTextEntry" and log.dock == FILL, "the log fills the rest")
    assert(by_text(side, "Copy Log", "DButton"), "copy log")
    assert(by_text(importer, "Bake Motion and Import", "DButton").enabled, "bake enabled with file access")

    -- Choosing a body motion goes through Model Hotloader's picker and shows the file.
    by_text(inputs, "Browse", "DButton"):DoClick()
    equal(#picks, 1, "picker opened")
    picks[1].done(true, { { name = "dance.vmd", displayPath = "C:/motions/dance.vmd" } })
    local entries = find_all(inputs, function(p) return p.class == "DTextEntry" and p.value == "C:/motions/dance.vmd" end)
    equal(#entries, 1, "body file shown")
    equal(MMDVMDNPC.Importer.State.meta.display_name, "dance", "name filled from the file")

    -- The library: search, categories, list and its actions left; details, music, playback right.
    sections[2]:DoClick()
    flush_timers()
    local manager = workspace.Pages.manager
    assert(IsValid(manager) and shown(manager) and not shown(importer), "manager shown, importer hidden")
    equal(sections[2].Selected, true, "manager selected")
    local listSide = flow(manager, LEFT)[1]
    local detailSide = flow(manager, FILL)[1]
    local list = find_all(listSide, function(p) return p.class == "DListView" end)[1]
    assert(list and list.dock == FILL, "motion list")
    local titles = {}
    for i, column in ipairs(list.Columns) do titles[i] = column.text end
    equal(table.concat(titles, "|"), "Motion ID|Category|Duration|Music|Camera|Built|Wheel", "list columns")
    assert(#find_all(listSide, function(p) return p.class == "DTextEntry" and p.placeholder == "Search name, artist, id, source, or music" end) == 1, "search")
    assert(#find_all(listSide, function(p) return p.class == "DComboBox" end) == 1, "categories")
    for _, action in ipairs({ "Rename", "☆ Add To Wheel", "Debug", "Delete Motion + Music", "Refresh" }) do
        assert(inside(by_text(manager, action, "DButton"), listSide), action .. " under the list")
    end
    for _, action in ipairs({ "Build Selected", "Play Built", "Stop", "Clear This Model", "Clear All Models For Motion",
        "Save Offset", "Preview Music Only", "Preview Motion", "Stop Music" }) do
        assert(inside(by_text(manager, action, "DButton"), detailSide), action .. " beside the list")
    end
    local settings = find_all(detailSide, function(p) return p.class == "DScrollPanel" end)[1]
    before(column_texts(settings), "Audio Sync", "Playback")
    for _, text in ipairs({ "Play music", "Omnidirectional music (no panning)", "Volume", "Music full-volume range" }) do
        assert(has_text(settings, text), "setting " .. text)
    end
    assert(#sent >= 2, "the library asked for the motions")

    -- A selected motion's details, then Open in window gives the floating Motion Manager.
    local dance = { id = "dance", displayName = "Dance", duration = 12, frameCount = 360,
        category = "__user_import", musicSound = "", hasCamera = true, built = false, link = "example.com" }
    MMDVMDNPC.MotionDetailsOrdered, MMDVMDNPC.MotionDetails.dance = { dance }, dance
    hook.Run("MMDVMDNPCMotionDetailsUpdated")
    flush_timers()
    equal(#list.lines, 1, "one motion listed")
    list:SelectItem(list.lines[1])
    assert(find_all(detailSide, function(p) return p.class == "DLabel" and p.text:find("Dance", 1, true) == 1 end)[1], "details shown")
    openWindow:DoClick()
    equal(closedCount(), 1, "spawn menu closed")
    local frames = created_of("DFrame")
    equal(#frames, 1, "Motion Manager window")
    assert(#find_all(frames[1], function(p) return p.class == "DListView" end) == 1, "window has the library")
    -- The importer section opens the importer window.
    sections[1]:DoClick()
    openWindow:DoClick()
    equal(closedCount(), 2, "spawn menu closed again")
    equal(#created_of("DFrame"), 2, "importer window")
    equal(store.nativeloader_motion_section, "import", "section remembered")
elseif scenario == "unavailable" then
    -- No file access: a notice with Resolve, the importer's controls disabled, until it comes.
    local on = false
    load_addon(true)
    local tab = load_tab()
    local panel = tab.Function()
    panel:Think()
    local importer = rawget(panel, "Workspace").Pages.import
    local notice = flow(importer, TOP)[1]
    assert(notice.visible, "notice shown")
    equal(notice.Text.text, "Model Hotloader is not installed: hot motion import is not available.", "notice")
    equal(notice.Resolve.text, "Resolve", "resolve")
    assert(not by_text(importer, "Bake Motion and Import", "DButton").enabled, "bake disabled")
    for _, browse in ipairs(find_all(importer, function(p) return p.text == "Browse" end)) do
        assert(not browse.enabled, "browse disabled")
    end
    file_access(function() return on end)
    hook.Run("MMDVMDNPCImportAvailabilityChanged")
    assert(notice.visible, "still unavailable")
    equal(notice.Text.text, "Hot motion import is not available right now.", "short notice")
    assert(notice.Settings.visible, "file access settings offered when it is turned off")
    on = true
    hook.Run("MMDVMDNPCImportAvailabilityChanged")
    assert(not notice.visible, "notice gone")
    assert(by_text(importer, "Bake Motion and Import", "DButton").enabled, "bake enabled")
    assert(IsValid(importer), "the tab keeps its importer")
elseif scenario == "windows" then
    -- The floating windows and their console commands build the same parts in Derma's look.
    file_access(function() return true end)
    load_addon(true)
    assert(isfunction(commands.mmdvmd_import) and isfunction(commands.mmdvmd_menu), "console commands")
    commands.mmdvmd_menu()
    local frame = created_of("DFrame")[1]
    assert(frame, "manager window")
    local root = flow(frame, FILL)[1]
    local order = {}
    for _, child in ipairs(flow(root)) do order[#order + 1] = child.class .. ":" .. child.dock end
    -- As before: the bar, the list, then the strips below it from the bottom up; the player's own music (ADR 0434)
    -- right above the offset's strip.
    equal(table.concat(order, " "), "DPanel:4 DLabel:5 DPanel:5 DPanel:5 DPanel:5 DPanel:5 DPanel:5 DListView:1", "manager window layout")
    assert(#find_all(flow(root, BOTTOM)[3], function(p) return p.text == "Choose Your Music…" end) == 1, "the own music strip is not above the offset's")
    local controls = flow(root, BOTTOM)[6]
    local buttons = {}
    for _, b in ipairs(flow(controls)) do buttons[#buttons + 1] = b.text end
    equal(table.concat(buttons, "|"), "Debug|Build Selected|Play Built|☆ Add To Wheel|Rename|Stop|Clear This Model|Clear All Models For Motion|Delete Motion + Music", "manager window actions")
    assert(rawget(by_text(root, "Build Selected", "DButton"), "Paint") == nil, "no light theme in the window")
    local list = flow(root, FILL)[1]
    equal(#list.Columns, 9, "the window keeps every column")
    frame:Close()
    assert(next(hooks.MMDVMDNPCMotionListUpdated or {}) == nil, "window hooks released")

    commands.mmdvmd_import()
    local importer = created_of("DFrame")[1]
    equal(MMDVMDNPC.Importer.Frame, importer, "importer window")
    local iroot = flow(importer, FILL)[1]
    local bottom = flow(iroot, BOTTOM)[1]
    local scroll = flow(iroot, FILL)[1]
    equal(scroll.class, "DScrollPanel", "one scroll of inputs")
    local texts = column_texts(scroll)
    before(texts, "Body Motion VMD", "Face/Flex VMDs (if they are stored in separate VMDs from the body motion)")
    before(texts, "Bake Options", "Import Log and Output")
    assert(inside(by_text(iroot, "Bake Motion and Import", "DButton"), bottom), "bake in the bottom bar")
    assert(rawget(by_text(iroot, "Bake Motion and Import", "DButton"), "Paint"), "the window's own bake button")
    assert(#find_all(iroot, function(p) return p.class == "DProgress" end) == 1, "progress")
    -- Opening it again brings the same window forward.
    equal(MMDVMDNPC.OpenMotionImporter(), importer, "one importer window")
    -- File access going away closes it and explains.
    mmdhl = nil
    hook.Run("MMDVMDNPCImportAvailabilityChanged")
    assert(not IsValid(importer), "window closed")
    assert(IsValid(MMDVMDNPC.Importer.ResolveFrame), "resolve window")
elseif scenario == "shared" then
    -- The tab and the window show the same chosen files and settings.
    local picks = file_access(function() return true end)
    load_addon(true)
    local tab = load_tab()
    local panel = tab.Function()
    panel:Think()
    local importer = rawget(panel, "Workspace").Pages.import
    local window = MMDVMDNPC.OpenMotionImporter()
    local wroot = flow(window, FILL)[1]
    by_text(wroot, "Browse", "DButton"):DoClick()
    picks[#picks].done(true, { { name = "camera_test.vmd", displayPath = "D:/camera_test.vmd" } })
    importer:Think()
    equal(#find_all(importer, function(p) return p.class == "DTextEntry" and p.value == "D:/camera_test.vmd" end), 1, "tab shows the window's file")
    local check = by_text(wroot, "Unify ground height (cancel stage placement)", "DCheckBoxLabel")
    check:SetValue(1)
    importer:Think()
    assert(by_text(importer, "Unify ground height (cancel stage placement)", "DCheckBoxLabel"):GetChecked(), "option shared")
    equal(store.mmdvmd_import_unify_ground, "1", "option remembered")
elseif scenario == "fallback" then
    -- An add-on copy without the builders still gets its windows from the tab.
    load_addon(false)
    local tab = load_tab()
    local panel = tab.Function()
    panel:Think()
    assert(not IsValid(rawget(panel, "Workspace")), "no workspace without builders")
    local launchers = rawget(panel, "Launchers")
    assert(IsValid(launchers), "launchers")
    local buttons = flow(launchers, LEFT)
    equal(#buttons, 2, "both windows")
    local opened
    MMDVMDNPC.OpenMotionManager = function() opened = "manager" end
    spawnmenu_window()
    by_text(launchers, "Motion Manager", "DButton"):DoClick()
    equal(opened, "manager", "window opened")
elseif scenario == "remote" then
    -- ADR 0365: on another player's server that blocks client Lua the importer is not there, nor is the tab.
    NATIVELOADER_VERIFIED_MULTIPLAYER = true
    local tabs = {}
    spawnmenu = {
        AddCreationTab = function(name, build) tabs[name] = build end,
        GetCreationTabs = function() return tabs end,
    }
    dofile(tabFile)
    assert(tabs["#nativeloader.motion_importer"] == nil, "no tab under the verified multiplayer start")
    NATIVELOADER_VERIFIED_MULTIPLAYER = nil
elseif scenario == "broken" then
    -- A builder that fails: one report, the window buttons instead, no retry every frame (review R4).
    load_addon(true)
    local reports = {}
    ErrorNoHalt = function(message) reports[#reports + 1] = message end
    MMDVMDNPC.BuildMotionImporter = function() error("builder failed") end
    local tab = load_tab()
    local panel = tab.Function()
    panel:Think()
    panel:Think()
    assert(not IsValid(rawget(panel, "Workspace")), "no workspace from a failing builder")
    equal(#reports, 1, "one report")
    assert(reports[1]:find("builder failed", 1, true), "the builder's error is reported")
    assert(IsValid(rawget(panel, "Launchers")), "window buttons instead")
    equal(#panel:GetChildren(), 1, "no half-built page left")
elseif scenario == "scale" then
    -- The importer's size follows the screen as External Models does (1 at 1080p, 2 at 2160p), times
    -- the player's mmd_vmd_npc_menu_scale (review R4: at 4K its text was half the spawn menu's).
    load_addon(true)
    equal(MMDVMDNPC.MenuScale(), 1, "1080p")
    ScrH = function() return 2160 end
    equal(MMDVMDNPC.MenuScale(), 2, "2160p")
    ScrH = function() return 1440 end
    equal(MMDVMDNPC.MenuScale(), 1440 / 1080, "1440p")
    ScrH = function() return 720 end
    equal(MMDVMDNPC.MenuScale(), 1, "below 1080p the screen adds nothing")
    ScrH = function() return 2160 end
    convar_set("mmd_vmd_npc_menu_scale", "0.75")
    equal(MMDVMDNPC.MenuScale(), 1.5, "the player's multiplier on top")
    ScrH = function() return 1080 end
elseif scenario == "guiscaler" then
    -- With GUI Scaler installed, the tab and its sections opt out of its second scaling (gScF), as
    -- Model Hotloader's panels do; without it nothing is marked (review R4).
    load_addon(true)
    local real = GetConVar
    GetConVar = function(name)
        if name == "guiscaler_scale_multiplier" then return nil end
        return real(name)
    end
    local tab = load_tab()
    local plain = tab.Function()
    plain:Think()
    local workspace = rawget(plain, "Workspace")
    assert(IsValid(workspace), "workspace")
    assert(not rawget(workspace, "gScF") and not rawget(workspace.OpenWindow, "gScF"), "nothing marked without GUI Scaler")
    GetConVar = real -- the mock answers every name, so GUI Scaler counts as installed
    local scaled = tab.Function()
    scaled:Think()
    workspace = rawget(scaled, "Workspace")
    assert(rawget(workspace, "gScF") and rawget(workspace.OpenWindow, "gScF"), "the tab's own buttons opt out")
    assert(rawget(workspace.Pages.import, "gScF"), "the importer section opts out")
    workspace.Show("manager")
    assert(rawget(workspace.Pages.manager, "gScF"), "a section built later opts out")
elseif scenario == "translations" then
    load_tab()
    translated = true
    callbacks["nativeloader_language/nativeloader_motion_tab"]()
    equal(phrases["nativeloader.motion_importer"], "translated:Motion importer", "tab title")
    local tab = spawnmenu.GetCreationTabs()["#nativeloader.motion_importer"]
    assert(tab.Tooltip:find("translated:", 1, true), "tooltip")
    callbacks["gmod_language/nativeloader_motion_tab"]()
elseif scenario == "quiet" then
    -- The user's report of 2026-11-14: a selection, an assignment or a build asks for the built flags
    -- alone (it asked for every motion's details, twice a click), and the Motion Manager updates its
    -- Built cells instead of rebuilding its rows.
    load_addon(true)
    receive("mmdvmd_list_response", 3, "a", "b", "c")
    details({ { "a" }, { "b" }, { "c" } })
    commands.mmdvmd_menu()
    flush_timers()
    local list = created_of("DListView")[1]
    equal(#list:GetLines(), 3, "manager rows")
    local builtColumn
    for i, column in ipairs(list.Columns) do
        if column.text == MMDVMDNPC.L("mmd_vmd_npc.manager.column_built") then builtColumn = i end
    end
    assert(builtColumn, "the Built column")
    local rowB
    for _, line in ipairs(list:GetLines()) do if line.MotionID == "b" then rowB = line end end
    equal(rowB:GetColumnText(builtColumn), MMDVMDNPC.L("mmd_vmd_npc.ui.missing"), "b not built yet")
    local detailsBefore, flagsBefore = sent_count("mmdvmd_motion_details_request"), sent_count("mmdvmd_built_flags_request")
    local npc = { valid = true }
    receive("mmdvmd_target_status", true, npc, "models/a.mdl", "NPC", "selected NPC")
    receive("mmdvmd_assignment_status", 1, npc, 1, true, "b", "models/a.mdl", "missing")
    receive("mmdvmd_build_done", true, "mmd_vmd_npc/built/b.json", "built", 0)
    flush_timers()
    equal(sent_count("mmdvmd_motion_details_request"), detailsBefore, "a selection, an assignment or a build asked for the details")
    equal(sent_count("mmdvmd_built_flags_request"), flagsBefore + 2, "the selection and the build did not ask for the built flags")
    receive("mmdvmd_built_flags", "models/a.mdl", false, 1, "b")
    flush_timers()
    equal(MMDVMDNPC.MotionDetails.b.built, true, "the built flag was not set")
    equal(list:GetLines()[1].valid, nil, "the manager rebuilt its rows for a built flag")
    equal(rowB:GetColumnText(builtColumn), MMDVMDNPC.L("mmd_vmd_npc.ui.built"), "the Built cell did not change")
    -- The same flags again change nothing; too many flags for one message ask for the details.
    receive("mmdvmd_built_flags", "models/a.mdl", false, 1, "b")
    equal(sent_count("mmdvmd_motion_details_request"), detailsBefore, "unchanged flags asked for the details")
    receive("mmdvmd_built_flags", "models/a.mdl", true, 0)
    equal(sent_count("mmdvmd_motion_details_request"), detailsBefore + 1, "a cut-off flag list did not ask for the details")
    -- An unchanged list asks for nothing; a changed one asks for the details.
    receive("mmdvmd_list_response", 3, "a", "b", "c")
    equal(sent_count("mmdvmd_motion_details_request"), detailsBefore + 1, "an unchanged list asked for the details")
    receive("mmdvmd_list_response", 4, "a", "b", "c", "d")
    equal(sent_count("mmdvmd_motion_details_request"), detailsBefore + 2, "a changed list did not ask for the details")
elseif scenario == "tool_list" then
    -- The tool's motion list is rebuilt only when what it shows changes.
    load_addon(true)
    named_timers()
    Panel.ComboBox = function(self) return new_panel("DComboBox", self) end
    input = { LookupBinding = function() return nil end, GetKeyCode = function() return 0 end, GetKeyName = function() return "" end,
        IsKeyTrapping = function() return false end, IsKeyDown = function() return false end }
    TOOL = {}
    dofile(addonDir .. "/../weapons/gmod_tool/stools/mmd_vmd_npc.lua")
    local cp = new_panel("ControlPanel")
    TOOL.BuildCPanel(cp)
    flush_named()
    local list
    for _, p in ipairs(created_of("DListView")) do if #p.Columns == 4 then list = p end end
    assert(list, "the tool's motion list")
    details({ { "a" }, { "b" }, { "c" } })
    flush_named()
    equal(#list:GetLines(), 3, "tool rows")
    local first = list:GetLines()[1]
    receive("mmdvmd_built_flags", "models/a.mdl", false, 1, "b")
    flush_named()
    details({ { "a" }, { "b", true }, { "c" } })
    flush_named()
    equal(list:GetLines()[1], first, "the list was rebuilt with nothing new to show")
    assert(first.valid ~= false, "a row was removed")
    details({ { "a" }, { "b", true }, { "c" }, { "d" } })
    flush_named()
    equal(#list:GetLines(), 4, "a new motion was not listed")
    -- The two new settings and their switches in the Build & Playback tab.
    equal(TOOL.ClientConVar.keep_flexes, "0", "keep expressions is off by default")
    equal(TOOL.ClientConVar.ragdoll_collision, "1", "ragdoll collision is on by default")
elseif scenario == "timeline" then
    -- The debug window's timeline (the user's request of 2026-11-14).
    load_addon(true)
    named_timers()
    -- Only sliders and check boxes have a Label child (the window styles every label it has).
    Panel.Label = false
    MMDVMDNPC.OpenDebugMenu("m", -1)
    local frame = MMDVMDNPC.DebugFrame
    assert(IsValid(frame) and IsValid(frame.Timeline), "the timeline")
    local strips = flow(frame, BOTTOM)
    equal(strips[#strips], frame.Timeline:GetParent(), "the timeline is the strip above the buttons")
    equal(frame.Timeline.dock, FILL, "the timeline fills its strip")
    frame.Timeline:PerformLayout(1000, 30)
    equal(frame.Timeline.Label.wide, 110, "a short label and a long bar")
    local function frame_payload(active, rows)
        local args = { true, "m", "", 0, 120, active, active - 1, active + 1, 30, 4.0, 0, 0, "Reference", "reference", "", rows }
        for i = 1, rows do
            for _, value in ipairs({ "bone" .. i, "src" .. i, "role", 0, 0, 0, 0, 0, 0, 0, 0, 0, true }) do args[#args + 1] = value end
        end
        args[#args + 1] = 0
        return unpack(args)
    end
    receive("mmdvmd_debug_response", frame_payload(10, 2))
    equal(#frame.Rows:GetLines(), 2, "the rows of the frame shown")
    local requests = sent_count("mmdvmd_debug_request")
    -- A drag: the knob held over many positions sends one request a burst, with the latest position.
    frame.Timeline.IsEditing = function() return true end
    for value = 20, 60, 5 do frame.Timeline:SetValue(value) end
    flush_named()
    equal(sent_count("mmdvmd_debug_request"), requests + 1, "a burst of positions sent more than one request")
    equal(frame.RequestedFrame, 60, "the latest position was not asked for")
    -- An answer while it is held: the frame and summary follow, the lists wait.
    receive("mmdvmd_debug_response", frame_payload(60, 3))
    equal(frame.ActiveFrame, 60, "the frame shown")
    equal(#frame.Rows:GetLines(), 2, "the lists were rebuilt while the knob was held")
    frame.Timeline.IsEditing = nil
    frame:Think()
    equal(#frame.Rows:GetLines(), 3, "the lists did not catch up when the knob was let go")
    -- The window's own buttons move the knob to the frame shown without asking again.
    requests = sent_count("mmdvmd_debug_request")
    receive("mmdvmd_debug_response", frame_payload(90, 1))
    flush_named()
    equal(sent_count("mmdvmd_debug_request"), requests, "moving the knob to the shown frame asked again")
    equal(frame.Timeline:GetValue(), 90, "the knob did not follow the frame shown")
elseif scenario == "debug_windows" then
    -- The user's request of 2026-11-24 (ADR 0264): hide the debug windows (motion and camera) and stay in debug
    -- mode, to move and take screenshots; the context menu's key, the player's own key, the console command or
    -- opening debug mode again shows them.
    load_addon(true)
    named_timers()
    Panel.Label = false
    MOUSE_FIRST = 107
    function Panel:MakePopup() self.popups = (rawget(self, "popups") or 0) + 1 end
    local notices = {}
    notification.AddLegacy = function(text) notices[#notices + 1] = tostring(text) end
    local keys = {}
    input = { IsKeyDown = function(code) return keys[code] == true end, IsMouseDown = function() return false end,
        GetKeyName = function(code) return code == 20 and "j" or nil end,
        LookupBinding = function(bind) return bind == "+menu_context" and "c" or nil end }
    gui = { IsGameUIVisible = function() return false end }
    function LocalPlayer() return { valid = true, IsTyping = function() return false end } end
    local function key(down) keys[20] = down hooks.Think.MMDVMDNPCDebugWindowsKey() end

    MMDVMDNPC.OpenDebugMenu("m", -1)
    local frame = MMDVMDNPC.DebugFrame
    assert(IsValid(frame) and IsValid(frame.HideWindows), "the hide button")
    equal(frame.HideWindows.text, "Hide windows", "the button's text")
    equal(frame.HideWindows.dock, RIGHT, "the button sits with Next at the right of the button strip")
    assert(tostring(frame.HideWindows.tooltip):find("Press C to show them again", 1, true), "the tooltip names the key")
    frame.CameraPreview:SetValue(1)
    local camera = MMDVMDNPC.CameraDebugPanel
    assert(IsValid(camera), "the camera debug panel")

    -- Hidden, not closed: debug mode stays on and nothing goes to the server.
    local closes = sent_count("mmdvmd_debug_close")
    frame.HideWindows:DoClick()
    assert(frame.visible == false and camera.visible == false, "both windows are hidden")
    assert(IsValid(frame) and IsValid(camera), "hiding closed a window")
    assert(MMDVMDNPC.DebugWindowsHidden(), "the hidden state")
    equal(sent_count("mmdvmd_debug_close"), closes, "hiding ended debug mode")
    assert(notices[#notices]:find("Press C to show them again", 1, true), "the notice names the context menu's key")
    -- The window's own steps (a playing preview, the timeline) leave them hidden.
    MMDVMDNPC.OpenDebugMenu("m", 5)
    assert(frame.visible == false, "a preview step showed the windows")

    -- The context menu's key shows both; the debug window takes the mouse and keyboard again.
    local popups = rawget(frame, "popups") or 0
    hooks.OnContextMenuOpen.MMDVMDNPCDebugWindows()
    assert(frame.visible and camera.visible, "the context menu's key did not show them")
    equal(rawget(frame, "popups"), popups + 1, "the debug window did not take the mouse again")
    assert(not MMDVMDNPC.DebugWindowsHidden(), "still hidden")
    hooks.OnContextMenuOpen.MMDVMDNPCDebugWindows()
    equal(rawget(frame, "popups"), popups + 1, "the context menu took the mouse from shown windows")

    -- The console command: 0 hides, 1 shows, nothing toggles.
    commands.mmdvmd_debug_panels(nil, nil, { "0" })
    assert(frame.visible == false and camera.visible == false, "0 did not hide")
    commands.mmdvmd_debug_panels(nil, nil, { "0" })
    equal(#notices, 2, "hiding hidden windows noticed again")
    commands.mmdvmd_debug_panels(nil, nil, {})
    assert(frame.visible and camera.visible, "a toggle did not show")
    commands.mmdvmd_debug_panels(nil, nil, { "1" })
    assert(frame.visible, "1 hid them")

    -- The player's own key: one press, one toggle; a held key toggles once; not while typing in a text field.
    convar_set("mmd_vmd_npc_debug_panels_key", "20")
    key(true)
    assert(frame.visible == false, "the key did not hide")
    assert(notices[#notices]:find("Press J to show them again", 1, true), "the notice names the player's key")
    key(true)
    assert(frame.visible == false, "a held key toggled again")
    key(false)
    key(true)
    assert(frame.visible, "the key did not show")
    key(false)
    vgui.GetKeyboardFocus = function() return { valid = true, GetClassName = function() return "TextEntry" end } end
    key(true)
    assert(frame.visible, "typing in a text field toggled the windows")
    key(false)
    vgui.GetKeyboardFocus = nil
    convar_set("mmd_vmd_npc_debug_panels_key", "0")
    key(true)
    assert(frame.visible, "no key set, yet a key toggled")
    key(false)

    -- Opening debug mode again from the console (or a menu) shows hidden windows.
    commands.mmdvmd_debug_panels(nil, nil, { "0" })
    commands.mmdvmd_debug(nil, nil, { "m" })
    assert(frame.visible and camera.visible, "debug mode opened again left the windows hidden")
    -- A window that closes ends the hidden state; with no window, nothing is hidden.
    commands.mmdvmd_debug_panels(nil, nil, { "0" })
    frame:Remove()
    camera:Remove()
    assert(not MMDVMDNPC.DebugWindowsHidden(), "hidden with no window")
    commands.mmdvmd_debug_panels(nil, nil, { "0" })
    assert(not MMDVMDNPC.DebugWindowsHidden(), "no window to hide, yet hidden")
    -- The tool's Advanced tab sets the key (the translations are in every catalog).
    for _, language in ipairs({ "en", "zh", "zh-tw", "ja", "ko", "fr", "ru", "ar", "es" }) do
        for _, phrase in ipairs({ "mmd_vmd_npc.debug.hide_panels", "mmd_vmd_npc.debug.hide_panels_tip_fmt",
            "mmd_vmd_npc.debug.panels_hidden_fmt", "mmd_vmd_npc.ui.debug_panels_key",
            "mmd_vmd_npc.ui.debug_panels_key_help" }) do
            local text = MMDVMDNPC.I18N[language] and MMDVMDNPC.I18N[language][phrase]
            assert(isstring(text) and text ~= "", language .. " has no " .. phrase)
            if phrase:find("_fmt", 1, true) then
                local _, count = text:gsub("%%s", "")
                equal(count, 1, language .. " " .. phrase .. " takes one key name")
            end
        end
    end
elseif scenario == "debug_tags" then
    -- GitHub issue 31 (ADR 0372): with the debug windows hidden, nothing of the player's is drawn: not the tags above
    -- the actors, their outlines or the build bar; they come back with the windows.
    load_addon(true)
    named_timers()
    Panel.Label = false
    function Panel:MakePopup() end
    input = { IsKeyDown = function() return false end, IsMouseDown = function() return false end,
        GetKeyName = function() return nil end, LookupBinding = function() return "c" end }
    function LocalPlayer() return { valid = true, IsTyping = function() return false end } end
    local tags, outlines, bars = 0, 0, 0
    halo = { Add = function() outlines = outlines + 1 end }
    draw.RoundedBox = function() bars = bars + 1 end
    -- The tags are drawn on the screen (HUDPaint): one title a tag.
    draw.SimpleText = function(text) if tostring(text):sub(1, 1) == "#" then tags = tags + 1 end end
    local point = { x = 0, y = 0, z = 86, Distance = function() return 100 end,
        ToScreen = function() return { x = 960, y = 540, visible = true } end }
    function EyePos() return point end
    function GetViewEntity() return { valid = true } end
    util.TraceLine = function() return { Hit = false } end
    local actor = { valid = true, OBBMins = function() return Vector(0, 0, 0) end, IsDormant = function() return false end,
        OBBMaxs = function() return Vector(0, 0, 72) end, LocalToWorld = function() return point end }
    MMDVMDNPC.AssignedActors = { order = { actor }, byEnt = { [actor] = { index = 1, motionID = "m", status = "built",
        first = true } } }
    MMDVMDNPC.BuildStatus = { status = "building", progress = 0.5, message = "m" }
    convar_set("mmd_vmd_npc_show_halos", "1")
    local function draw_all()
        tags, outlines, bars = 0, 0, 0
        hooks.HUDPaint.MMDVMDNPCAssignedActorLabels()
        hooks.PreDrawHalos.MMDVMDNPCAssignedActorHalos()
        hooks.HUDPaint.MMDVMDNPCBuildProgressHUD()
        return tags, outlines, bars
    end
    -- Without debug mode the tags, outlines and the bar are drawn.
    local t, o, b = draw_all()
    assert(t == 1 and o == 1 and b > 0, "nothing drawn before debug mode: " .. t .. " " .. o .. " " .. b)
    MMDVMDNPC.OpenDebugMenu("m", -1)
    t, o, b = draw_all()
    assert(t == 1 and o == 1 and b > 0, "debug mode with its windows shown hid the tags")
    -- Hide windows: nothing of the player's on the screen.
    MMDVMDNPC.DebugFrame.HideWindows:DoClick()
    assert(MMDVMDNPC.DebugWindowsHidden(), "the windows did not hide")
    t, o, b = draw_all()
    equal(t, 0, "tags above the actors with the windows hidden")
    equal(o, 0, "the actors' outlines with the windows hidden")
    equal(b, 0, "the build bar with the windows hidden")
    -- Shown again (the context menu's key): the tags come back.
    hooks.OnContextMenuOpen.MMDVMDNPCDebugWindows()
    t, o, b = draw_all()
    assert(t == 1 and o == 1 and b > 0, "the tags did not come back with the windows")
elseif scenario == "dance_music" then
    -- The user's report of 2026-11-16: a dance's music ends with its dancer, also without the server's stop, and an
    -- NPC spawned later at the dancer's entity index does not bring the song back.
    load_addon(false)
    named_timers()
    -- GMod's string helpers the music's file lookup uses.
    string.Replace = string.Replace or function(s, a, b) return (s:gsub(a:gsub("%p", "%%%0"), (b:gsub("%%", "%%%%")))) end
    string.StartWith = string.StartWith or function(s, p) return s:sub(1, #p) == p end
    local function at(x) return { x = x, y = 0, z = 0, Distance = function(a, b) return math.abs(a.x - b.x) end } end
    local entities = {}
    function Entity(index) return entities[index] or { valid = false } end
    local function npc(index) local e = { valid = true, GetPos = function() return at(0) end } entities[index] = e return e end
    function LocalPlayer() return { valid = true, GetPos = function() return at(10) end } end
    GMOD_CHANNEL_STOPPED = 0
    local channels = {}
    sound = { PlayFile = function(_, _, callback)
        local c = { valid = true, state = 0, playing = false }
        function c:Play() self.playing, self.state = true, 1 end
        function c:Stop() self.playing, self.stopped, self.state = false, true, 0 end
        function c:Pause() self.playing = false end
        function c:SetVolume(v) self.volume = v end
        function c:SetTime() end
        function c:GetState() return self.state end
        channels[#channels + 1] = c
        callback(c)
    end }
    local dancer = npc(42)
    receive("mmdvmd_audio_start", 7, "music/song.mp3", 42, 0, CurTime(), 1)
    flush_named()
    local channel = channels[1]
    assert(channel and channel.playing, "the music did not start")
    hooks.Think.MMDVMDNPCAudioFollow()
    equal(channel.volume, 1, "the music near its dancer")
    -- The dancer dies or is removed, and no stop arrives from the server: the song ends.
    dancer.valid = false
    hooks.Think.MMDVMDNPCAudioFollow()
    assert(channel.stopped, "a removed dancer's music kept playing")
    equal(MMDVMDNPC.AudioChannels[7], nil, "the removed dancer's music kept its channel")
    -- An NPC spawned later at the same index: nothing comes back.
    npc(42)
    hooks.Think.MMDVMDNPCAudioFollow()
    assert(not channel.playing and #channels == 1, "a new NPC at the dancer's index brought the song back")
    -- A start that arrives before its dancer is networked waits for it, then follows it.
    receive("mmdvmd_audio_start", 8, "music/song.mp3", 43, 0, CurTime(), 1)
    flush_named()
    local early = channels[2]
    hooks.Think.MMDVMDNPCAudioFollow()
    assert(early and early.playing and not early.stopped, "a start before its dancer was networked was dropped")
    npc(43)
    hooks.Think.MMDVMDNPCAudioFollow()
    equal(early.volume, 1, "the music once its dancer arrived")
elseif scenario == "music_resync" then
    -- ADR 0433 (the user's report of 2026-12-20): a hitch left the music ahead of the dance for good. Each client keeps
    -- its song where the dance is: a big drift is put back once, a small one only once it lasts, a hitch's own frame
    -- is not read, a pause and a resume move with the dance's epoch, the song waits while the game stands still and
    -- until its offset is reached.
    load_addon(false)
    named_timers()
    string.Replace = string.Replace or function(s, a, b) return (s:gsub(a:gsub("%p", "%%%0"), (b:gsub("%%", "%%%%")))) end
    string.StartWith = string.StartWith or function(s, p) return s:sub(1, #p) == p end
    MMDVMDNPC.NormalizeMotionID = function(id) id = tostring(id or ""):lower() return id ~= "" and id or nil end
    GMOD_CHANNEL_STOPPED, GMOD_CHANNEL_PLAYING, GMOD_CHANNEL_PAUSED = 0, 1, 2
    local cur, real = 100, 500
    function CurTime() return cur end
    function RealTime() return real end
    function SysTime() return real end
    local channels = {}
    -- One frame: the game's clock moves by game, real time by wall, a playing song by song (real time by default).
    local function frame(game, wall, song)
        wall = wall or game
        cur, real = cur + game, real + wall
        for _, c in ipairs(channels) do if c.state == GMOD_CHANNEL_PLAYING then c.pos = c.pos + (song or wall) end end
        hooks.Think.MMDVMDNPCAudioFollow()
    end
    -- Frames of a sixtieth of a second, every clock alike.
    local function run(seconds)
        for _ = 1, math.max(1, math.floor(seconds * 60 + 0.5)) do frame(1 / 60) end
    end
    local function at(x) return { x = x, y = 0, z = 0, Distance = function(a, b) return math.abs(a.x - b.x) end } end
    local dancer = { valid = true, GetPos = function() return at(0) end }
    function Entity(index) return index == 42 and dancer or { valid = false } end
    function LocalPlayer() return { valid = true, GetPos = function() return at(10) end } end
    -- Where a seek lands (exactly by default).
    local land = function(t) return t end
    sound = { PlayFile = function(path, _, callback)
        local c = { valid = true, state = GMOD_CHANNEL_STOPPED, pos = 0, seeks = {}, path = path }
        function c:Play() self.state = GMOD_CHANNEL_PLAYING end
        function c:Pause() self.state = GMOD_CHANNEL_PAUSED end
        function c:Stop() self.state, self.stopped = GMOD_CHANNEL_STOPPED, true end
        function c:SetVolume(v) self.volume = v end
        function c:SetTime(t) self.pos = land(t) self.seeks[#self.seeks + 1] = t end
        function c:GetTime() return self.pos end
        function c:GetLength() return 600 end
        function c:GetState() return self.state end
        channels[#channels + 1] = c
        callback(c)
    end }
    local function close(a, b, what, tolerance)
        assert(math.abs(a - b) < (tolerance or 1e-6), what .. ": " .. tostring(a) .. " ~= " .. tostring(b))
    end

    -- A dance started now with the song at its start; the epoch at full precision wins over the float.
    receive("mmdvmd_audio_start", 7, "music/song.mp3", 42, 0, cur - 0.002, 1, "other", cur)
    flush_named()
    local c = channels[1]
    assert(c and c.state == GMOD_CHANNEL_PLAYING, "the music did not start")
    equal(#c.seeks, 0, "a song at its start was moved")
    local state = MMDVMDNPC.AudioChannels[7]
    close(state.startTime, cur, "the start's epoch")
    run(2)
    equal(#c.seeks, 0, "a song in place was moved")
    -- A small drift stays.
    c.pos = c.pos + 0.05
    run(0.5)
    equal(#c.seeks, 0, "a drift under the threshold was corrected")
    c.pos = c.pos - 0.05
    -- A hitch of 1.5 s inside a frame, before this hook: the song has played on, the game's clock catches up only in the
    -- next frame, by the half second Source allows a frame (measured in the PoC). The hitch's frame is not read, and the
    -- next one puts the song where the dance is, once.
    frame(1 / 60, 1.5)
    equal(#c.seeks, 0, "the song was read in the hitch's own frame")
    frame(0.5, 1 / 60)
    equal(#c.seeks, 1, "the song stayed ahead after a hitch")
    close(c.pos, cur - state.startTime, "the song was not put where the dance is")
    equal(state.resyncs, 1, "the correction was not counted")
    run(1)
    equal(#c.seeks, 1, "the song was moved again after the hitch")
    -- A half second hitch costs the game nothing: the song is not moved at all.
    frame(1 / 60, 0.5)
    frame(0.5, 1 / 60)
    run(1)
    equal(#c.seeks, 1, "a hitch that cost the game nothing moved the song")
    -- A drift between the thresholds is corrected once it lasts.
    c.pos = c.pos + 0.2
    frame(1 / 60)
    equal(#c.seeks, 1, "a middling drift was corrected at once")
    run(0.1)
    equal(#c.seeks, 1, "a middling drift was corrected before it lasted")
    run(0.15)
    equal(#c.seeks, 2, "a lasting middling drift was not corrected")
    close(c.pos, cur - state.startTime, "the lasting drift was not put back")

    -- The server pauses the dance; five seconds later it resumes with its epoch moved on by the pause.
    run(0.5)
    receive("mmdvmd_audio_pause", 7, true, state.startTime)
    equal(c.state, GMOD_CHANNEL_PAUSED, "the pause did not pause the song")
    local heldAt = c.pos
    run(5)
    equal(c.pos, heldAt, "a paused song moved")
    receive("mmdvmd_audio_pause", 7, false, state.startTime + 5)
    equal(c.state, GMOD_CHANNEL_PLAYING, "the resume did not play the song")
    close(c.pos, cur - state.startTime, "the resumed song is not where the dance is")
    close(c.pos, heldAt, "the resume moved the song", 0.02)

    -- The game stands still (single player's pause menu, where Think stops and PostRender goes on): the song waits,
    -- and goes on where the dance is.
    run(0.5)
    local seeks = #c.seeks
    local function paused_frame()
        real = real + 1 / 60
        for _, ch in ipairs(channels) do if ch.state == GMOD_CHANNEL_PLAYING then ch.pos = ch.pos + 1 / 60 end end
        hooks.PostRender.MMDVMDNPCAudioFollow()
    end
    for _ = 1, 12 do paused_frame() end
    equal(c.state, GMOD_CHANNEL_PAUSED, "the song played on while the game stood still")
    for _ = 1, 180 do paused_frame() end
    frame(1 / 60)
    equal(c.state, GMOD_CHANNEL_PLAYING, "the song did not go on with the game")
    close(c.pos, cur - state.startTime, "the song did not go on where the dance is")
    equal(#c.seeks, seeks + 1, "not one seek after the game's pause")

    -- A negative offset: the dance starts two seconds into the song.
    receive("mmdvmd_audio_start", 8, "music/song.mp3", 42, -2, cur, 1, "other", cur)
    flush_named()
    local early = channels[2]
    close(early.pos, 2, "a negative offset did not start the song two seconds in")
    -- A positive offset: the song waits three seconds; a start that came early waits for it.
    receive("mmdvmd_audio_start", 9, "music/song.mp3", 42, 3, cur, 1, "other", cur)
    flush_named()
    local late = channels[3]
    frame(1 / 60)
    equal(late.state, GMOD_CHANNEL_PAUSED, "a song started before its offset played")
    run(3)
    equal(late.state, GMOD_CHANNEL_PLAYING, "the song did not start at its offset")
    assert(late.pos < 0.1, "the song did not start at its beginning: " .. tostring(late.pos))
    -- The game's time scale: the song plays at the game's speed.
    convar_set("host_timescale", "0.5")
    local rated
    late.SetPlaybackRate = function(_, r) rated = r end
    frame(1 / 60)
    equal(rated, 0.5, "the song did not follow the game's time scale")
    convar_set("host_timescale", "1")

    -- A seek on a playing channel lands behind its aim while the buffer refills (0.1 s here): the next seek aims that much
    -- ahead, and the song stays.
    land = function(t) return t - 0.1 end
    receive("mmdvmd_audio_start", 11, "music/song.mp3", 42, 0, cur - 50, 1, "other", cur - 50)
    flush_named()
    local lagging = channels[#channels]
    run(2)
    local behind = MMDVMDNPC.AudioChannels[11]
    assert(#lagging.seeks <= 2, "seeks followed each other: " .. #lagging.seeks)
    close(lagging.pos, cur - behind.startTime, "the second seek did not land in place", 0.02)
    close(behind.seekBias, 0.1, "the seek's landing was not learnt", 0.01)
    local settled = #lagging.seeks
    run(5)
    equal(#lagging.seeks, settled, "a song in place was moved again")
    -- A channel whose seeks land 0.12 s behind whatever they aim at keeps that drift after two tries.
    land = function() return (cur - (cur - 50)) - 0.12 end
    local stubbornStart = cur - 50
    land = function() return (cur - stubbornStart) - 0.12 end
    receive("mmdvmd_audio_start", 12, "music/song.mp3", 42, 0, stubbornStart, 1, "other", stubbornStart)
    flush_named()
    local stubborn = channels[#channels]
    run(3)
    local tries = #stubborn.seeks
    assert(tries <= 3, "seeks followed each other for a drift they could not remove: " .. tries)
    run(5)
    equal(#stubborn.seeks, tries, "the channel kept seeking")
    -- A hitch is still corrected on it.
    frame(1 / 60, 1.5)
    frame(0.5, 1 / 60)
    equal(#stubborn.seeks, tries + 1, "a hitch was not corrected on a channel with a wider tolerance")

    -- A start with no music of its own plays nothing.
    local count = #channels
    receive("mmdvmd_audio_start", 10, "", 42, 0, cur, 1, "other", cur)
    flush_named()
    equal(#channels, count, "a dance without music played something")
elseif scenario == "own_music" then
    -- ADR 0434 (the user's request of 2026-12-20): a player's own music for a dance, chosen through the importer's file
    -- access, copied to this computer's data and kept with its own offset; it plays instead of the dance's music (or
    -- gives a dance without music one), and Use the dance's music goes back.
    local available = true
    local picks = file_access(function() return available end)
    load_addon(true)
    named_timers()
    string.Replace = string.Replace or function(s, a, b) return (s:gsub(a:gsub("%p", "%%%0"), (b:gsub("%%", "%%%%")))) end
    string.StartWith = string.StartWith or function(s, p) return s:sub(1, #p) == p end
    MMDVMDNPC.NormalizeMotionID = function(id) id = tostring(id or ""):lower() return id ~= "" and id or nil end
    local disk = {}
    file.Write = function(p, v) disk[p] = v end
    file.Append = function(p, v) disk[p] = (disk[p] or "") .. v end
    file.Exists = function(p) return disk[p] ~= nil end
    file.Size = function(p) return disk[p] and #disk[p] or -1 end
    file.Delete = function(p) disk[p] = nil end
    file.Rename = function(a, b) if not disk[a] then return false end disk[b], disk[a] = disk[a], nil return true end
    local changed = {}
    hook.Add("MMDVMDNPCOwnMusicChanged", "test", function(id) changed[#changed + 1] = id end)
    local Music = MMDVMDNPC.Music
    assert(Music and Music.CanChooseOwn(), "file access is there, yet the choice is not")
    local answers = {}
    Music.ChooseOwn("m", function(ok, message) answers[#answers + 1] = { ok, message } end)
    equal(#picks, 1, "no file dialog")
    equal(picks[1].request.multiple, false, "one file at a time")
    -- The file arrives in two parts.
    local parts = { "OggS" .. string.rep("a", 6), string.rep("b", 6) }
    local item = { name = "mine.ogg", Read = function(_, opts, done)
        local index = opts.offset == 0 and 1 or 2
        done(true, parts[index], { size = 16, eof = index == 2 })
    end }
    picks[1].done(true, { item }, {})
    equal(#answers, 1, "the choice did not answer")
    assert(answers[1][1], "the copy failed: " .. tostring(answers[1][2]))
    equal(disk["mmd_vmd_npc/own_music/m.ogg"], parts[1] .. parts[2], "the copy is not the file")
    equal(changed[1], "m", "no change was announced")
    local sound, offset, own = Music.ForMotion("m", "data/mmd_vmd_npc/music/m.mp3", 0.5)
    equal(sound, "data/mmd_vmd_npc/own_music/m.ogg", "the dance's music played instead of the player's")
    equal(offset, 0, "the player's music took the dance's offset")
    assert(own, "not marked as the player's")
    assert(Music.HasOwn("m") and not Music.HasOwn("n"), "the list's marks")
    assert(Music.SetOwnOffset("m", 2.5), "the offset was not kept")
    equal(select(2, Music.ForMotion("m", "", 0)), 2.5, "the player's offset")
    Music.SetOwnOffset("m", 100)
    equal(select(2, Music.ForMotion("m", "", 0)), Music.OwnOffsetLimit, "the offset is not limited")
    assert(not Music.SetOwnOffset("n", 1), "an offset for music never chosen")
    -- An audio file of another type is refused, and the earlier choice stays.
    Music.ChooseOwn("m", function(ok, message) answers[#answers + 1] = { ok, message } end)
    picks[2].done(true, { { name = "notes.txt", Read = function(_, _, done) done(true, "hello", { size = 5, eof = true }) end } }, {})
    assert(not answers[2][1], "a file that is no audio was taken")
    for path in pairs(disk) do assert(not path:find("_new", 1, true), "a refused copy left " .. path) end
    -- A read that fails half way keeps the earlier copy whole.
    Music.ChooseOwn("m", function(ok, message) answers[#answers + 1] = { ok, message } end)
    picks[3].done(true, { { name = "broken.ogg", Read = function(_, opts, done)
        if opts.offset == 0 then done(true, "OggS" .. string.rep("z", 6), { size = 20, eof = false }) else done(false, "gone") end
    end } }, {})
    assert(not answers[3][1], "a half-read file was taken")
    equal(disk["mmd_vmd_npc/own_music/m.ogg"], parts[1] .. parts[2], "a half-read file spoiled the earlier copy")
    for path in pairs(disk) do assert(not path:find("_new", 1, true), "a half-read copy left " .. path) end
    equal(Music.ForMotion("m", "", 0), "data/mmd_vmd_npc/own_music/m.ogg", "a refused file replaced the choice")

    -- The Motion Manager: its line says which music plays, the offset field edits the player's music's offset.
    local root = new_panel("DPanel")
    MMDVMDNPC.BuildMotionManager(root, {})
    details({ { "m", true }, { "n", false } })
    flush_timers()
    local list = created_of("DListView")[1]
    local musicColumn
    for i, column in ipairs(list.Columns) do if column.text == "Music" then musicColumn = i end end
    equal(list.lines[1]:GetColumnText(musicColumn), "yours", "the list does not show the player's music")
    list:SelectItem(list.lines[1])
    assert(has_text(root, "Plays your music: mine.ogg (only on this computer; other players hear the dance's own music)."), "the line does not name the player's music")
    local offsetEntry = created_of("DNumberWang")[1]
    equal(offsetEntry.value, Music.OwnOffsetLimit, "the field does not show the player's offset")
    local saves = sent_count("mmdvmd_audio_settings_save")
    offsetEntry.value = 1.25
    by_text(root, "Save Offset", "DButton"):DoClick()
    equal(sent_count("mmdvmd_audio_settings_save"), saves, "the player's offset went to the server")
    equal(select(2, Music.ForMotion("m", "", 0)), 1.25, "Save Offset did not keep the player's offset")
    -- Use the dance's music: the file goes, the dance's music and offset are back.
    MMDVMDNPC.AudioOffsets.m = 0.75
    by_text(root, "Use the Dance's Music", "DButton"):DoClick()
    equal(disk["mmd_vmd_npc/own_music/m.ogg"], nil, "the player's file stayed")
    equal(Music.ForMotion("m", "data/x.mp3", 0.5), "data/x.mp3", "the player's music still plays")
    equal(offsetEntry.value, 0.75, "the field did not go back to the dance's offset")
    flush_timers()
    equal(list.lines[1]:GetColumnText(musicColumn), "no", "the list still shows the player's music")
    -- Without file access: the line says why, and Choose opens the window that explains it.
    available = false
    local resolved = 0
    MMDVMDNPC.OpenImporterResolve = function() resolved = resolved + 1 end
    hook.Run("MMDVMDNPCImportAvailabilityChanged")
    assert(#find_all(root, function(p) return p.text:find("Choosing a file is not available here: turned off", 1, true) ~= nil end) == 1,
        "the line does not say why the choice is not available")
    by_text(root, "Choose Your Music…", "DButton"):DoClick()
    equal(resolved, 1, "Choose did not explain itself without file access")
    equal(#picks, 3, "a dialog opened without file access")
    -- Without the importer at all.
    mmdhl = nil
    assert(not Music.CanChooseOwn(), "no file access, yet a choice")
    -- The phrases are in every catalog.
    for _, language in ipairs({ "en", "zh", "zh-tw", "ja", "ko", "fr", "ru", "ar", "es" }) do
        for _, phrase in ipairs({ "mmd_vmd_npc.own_music.choose", "mmd_vmd_npc.own_music.choose_tip", "mmd_vmd_npc.own_music.use_dance",
            "mmd_vmd_npc.own_music.use_dance_tip", "mmd_vmd_npc.own_music.status_own_fmt", "mmd_vmd_npc.own_music.status_dance",
            "mmd_vmd_npc.own_music.unavailable_fmt", "mmd_vmd_npc.own_music.offset_help", "mmd_vmd_npc.own_music.column",
            "mmd_vmd_npc.own_music.no_importer", "mmd_vmd_npc.own_music.chosen_fmt", "mmd_vmd_npc.own_music.picker_title",
            "mmd_vmd_npc.own_music.purpose", "mmd_vmd_npc.debug.play_from", "mmd_vmd_npc.debug.play_from_tip",
            "mmd_vmd_npc.debug.stop_replay", "mmd_vmd_npc.debug.stop_replay_tip" }) do
            local text = MMDVMDNPC.I18N[language] and rawget(MMDVMDNPC.I18N[language], phrase)
            assert(isstring(text) and text ~= "", language .. " has no " .. phrase)
            assert(language == "en" or text ~= MMDVMDNPC.I18N.en[phrase], language .. " keeps the English " .. phrase)
            if phrase:find("_fmt", 1, true) then
                local _, n = text:gsub("%%s", "")
                equal(n, 1, language .. " " .. phrase .. " takes one value")
            end
        end
    end
elseif scenario == "debug_replay" then
    -- ADR 0435 (the user's request of 2026-12-20): the debug window starts the dance at a frame; the timeline follows
    -- it, a preview step stops it, and when it stops the window shows the frame it stopped at.
    load_addon(true)
    named_timers()
    Panel.Label = false
    local cur = 100
    function CurTime() return cur end
    -- sh_core's, which the request's settings call.
    MMDVMDNPC.NormalizeTravelSettings = function() return 100, 100, 0 end
    local writes = {}
    for _, name in ipairs({ "WriteString", "WriteBool", "WriteFloat", "WriteInt", "WriteUInt", "WriteDouble" }) do
        net[name] = function(value) writes[#writes + 1] = value end
    end
    MMDVMDNPC.OpenDebugMenu("m", -1)
    local frame = MMDVMDNPC.DebugFrame
    assert(IsValid(frame.PlayFrom) and IsValid(frame.StopReplay), "the window's Play From Frame and Stop Dance")
    equal(frame.PlayFrom.text, "Play From Frame", "the button's text")
    local args = { true, "m", "", 0, 120, 30, 29, 31, 30, 4.0, 0, 0, "Reference", "reference", "", 0, 0 }
    receive("mmdvmd_debug_response", unpack(args))
    frame.FrameEntry:SetValue("45")
    writes = {}
    local plays = sent_count("mmdvmd_play_request")
    frame.PlayFrom:DoClick()
    equal(sent_count("mmdvmd_play_request"), plays + 1, "no play request")
    equal(writes[1], "m", "the request does not name the window's motion")
    equal(writes[#writes], 45, "the request does not end with the frame")
    -- The previous dance's stop, before this one's countdown, leaves the replay alone.
    local dancer = { valid = true }
    receive("mmdvmd_play_status", "stopped", "playback stopped", dancer, 5, 0, cur)
    assert(frame.danceReplay, "the previous dance's stop ended the replay")
    receive("mmdvmd_play_status", "countdown", "starts in 2.0", dancer, 5, 0, cur)
    -- Playing: the epoch puts frame 45 now; a second later the timeline shows frame 75.
    receive("mmdvmd_play_status", "playing", "built/m.json", dancer, 5, cur - 1.5, cur)
    cur = cur + 1
    frame:Think()
    equal(frame.Timeline:GetValue(), 75, "the timeline does not follow the dance")
    local debugRequests = sent_count("mmdvmd_debug_request")
    equal(sent_count("mmdvmd_debug_request"), debugRequests, "following the dance asked for frames")
    -- Paused, the timeline holds.
    receive("mmdvmd_play_status", "paused", "playback paused", dancer, 5, 0, cur)
    cur = cur + 1
    frame:Think()
    equal(frame.Timeline:GetValue(), 75, "the timeline moved while the dance was paused")
    receive("mmdvmd_play_status", "playing", "playback resumed", dancer, 5, cur - 2.5, cur)
    frame:Think()
    equal(frame.Timeline:GetValue(), 75, "the resumed dance is not on its frame")
    -- Stop Dance a second later, the window hidden meanwhile (its Think does not run): the stop goes out, and the
    -- window shows the frame the dance stopped at, from its epoch, once it has.
    cur = cur + 1
    local stops = sent_count("mmdvmd_stop_request")
    frame.StopReplay:DoClick()
    equal(sent_count("mmdvmd_stop_request"), stops + 1, "Stop Dance sent no stop")
    receive("mmdvmd_play_status", "stopped", "playback stopped", dancer, 5, 0, cur)
    assert(not frame.danceReplay, "the stop did not end the replay")
    equal(frame.RequestedFrame, 105, "the window does not show the frame the dance stopped at")
    -- A preview step during a replay stops the dance first.
    frame.PlayFrom:DoClick()
    receive("mmdvmd_play_status", "countdown", "starts in 2.0", dancer, 5, 0, cur)
    stops = sent_count("mmdvmd_stop_request")
    frame.Next:DoClick()
    equal(sent_count("mmdvmd_stop_request"), stops + 1, "a preview step left the dance playing")
    assert(not frame.danceReplay, "a preview step kept the replay")
    -- A motion not built for the actor: the replay ends with the server's answer.
    frame.PlayFrom:DoClick()
    receive("mmdvmd_play_status", "missing_build", "not built", NULL or { valid = false }, 0, 0, cur)
    assert(not frame.danceReplay, "a missing build kept the replay")
    -- The frame is limited to the motion.
    frame.FrameEntry:SetValue("9999")
    writes = {}
    frame.PlayFrom:DoClick()
    equal(writes[#writes], 120, "a frame past the end was asked for")
elseif scenario == "actor_tags" then
    -- The lead's finding of 2026-12-20: the tags over the actors are drawn on the screen (HUDPaint), not in the world,
    -- where draw.RoundedBox's corner texture ended path tracing for the frame; behind the camera, a wall or the edge of
    -- the screen they are left out, far ones fade, and none while the actor dances.
    load_addon(true)
    local V = {}
    V.__index = V
    local function vec(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
    function V:Distance(o) return math.sqrt((self.x - o.x) ^ 2 + (self.y - o.y) ^ 2 + (self.z - o.z) ^ 2) end
    local screen = { x = 960, y = 540, visible = true }
    function V:ToScreen() return screen end
    function Vector(x, y, z) return vec(x or 0, y or 0, z or 0) end
    local eye = vec(0, 0, 0)
    function EyePos() return eye end
    function GetViewEntity() return { valid = true } end
    function LocalPlayer() return { valid = true } end
    local wall, traces = false, 0
    util.TraceLine = function() traces = traces + 1 return { Hit = wall } end
    local now = 10
    function RealTime() return now end
    local actor = { valid = true, OBBMaxs = function() return vec(0, 0, 72) end, IsDormant = function() return false end }
    actor.LocalToWorld = function(_, v) return vec(actor.x or 100, 0, v.z) end
    MMDVMDNPC.AssignedActors = { order = { actor }, byEnt = { [actor] = { index = 1, motionID = "m", status = "built", first = true } } }
    local drawn
    draw.SimpleText = function(text, _, _, _, color) if tostring(text):sub(1, 1) == "#" then drawn = color end end
    local function tag()
        drawn = nil
        hooks.HUDPaint.MMDVMDNPCAssignedActorLabels()
        return drawn
    end
    assert(not (hooks.PostDrawTranslucentRenderables and hooks.PostDrawTranslucentRenderables.MMDVMDNPCAssignedActorLabels),
        "the tags are still drawn in the world")
    assert(tag(), "no tag over the actor")
    equal(tag().a, 255, "a near tag faded")
    -- Behind the camera, off the screen: none.
    screen.visible = false
    assert(not tag(), "a tag behind the camera")
    screen = { x = 5000, y = 540, visible = true }
    assert(not tag(), "a tag off the screen")
    screen = { x = 960, y = 540, visible = true }
    -- Behind a wall: none, with one trace a tenth of a second.
    now = now + 1
    wall = true
    traces = 0
    assert(not tag(), "a tag behind a wall")
    tag() tag()
    equal(traces, 1, "more than one trace a tenth of a second")
    now = now + 0.2
    wall = false
    assert(tag(), "the tag did not come back once the wall was gone")
    -- Far away: it fades, then goes.
    actor.x = 1500
    now = now + 0.2
    local faded = tag()
    assert(faded and faded.a > 0 and faded.a < 255, "a far tag did not fade")
    actor.x = 1900
    assert(not tag(), "a tag past the fade")
    actor.x = 100
    -- While its motion plays: none.
    MMDVMDNPC.ActivePlaybackEnts[actor] = true
    assert(not tag(), "a tag over a dancing actor")
else
    error("unknown scenario " .. tostring(scenario))
end
print("PASS " .. scenario)
