-- Rows of a settings page in a narrow column (nativeloader/panel_rows.lua): the shipped file on small stand-ins of the game's controls, which
-- are laid out by the shipped code and by the game's own rules for docking. luajit panel_rows_harness.lua <companion lua folder> <scenario>
local dir, scenario = assert(arg[1], "usage: panel_rows_harness.lua <companion lua> <scenario>"), arg[2] or "slider"
local function eq(a, b, why) if a ~= b then error((why or "") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
NODOCK, FILL, LEFT, RIGHT, TOP, BOTTOM = 0, 1, 2, 3, 4, 5
function istable(v) return type(v) == "table" end
-- letters: half as wide as high; an add-on may bring larger ones
local FONTS, current = {DermaDefault = 13, Big = 26}, nil
surface = {SetFont = function(n) current = assert(FONTS[n], "a font that is not there: " .. tostring(n)) end, GetTextSize = function(t) return #t * current * .5, current end}

-- A panel: size, place, docking, font and words. Layout is asked for and done afterwards, as in the game.
local dirty = {}
local P = {} P.__index = P
local function panel(parent, w, h) local p = setmetatable({parent = parent, children = {}, x = 0, y = 0, w = w or 64, h = h or 24, dock = NODOCK, visible = true, font = "DermaDefault", pad = {0, 0, 0, 0}}, P) if parent then parent.children[#parent.children + 1] = p end dirty[p] = true return p end
function P:GetParent() return self.parent end function P:GetWide() return self.w end function P:GetTall() return self.h end
function P:SetSize(w, h) if w ~= self.w or h ~= self.h then self.w, self.h = w, h dirty[self] = true if self.dock ~= NODOCK and self.parent then dirty[self.parent] = true end end end
function P:SetWide(w) self:SetSize(w, self.h) end function P:SetTall(h) self:SetSize(self.w, h) end function P:SetPos(x, y) self.x, self.y = x, y end
function P:Dock(d) self.dock = d if self.parent then dirty[self.parent] = true end end function P:SetVisible(b) self.visible = b if self.parent then dirty[self.parent] = true end end
function P:GetFont() return self.font end function P:GetText() return self.text or "" end function P:SetText(t) self.text = t dirty[self] = true end
function P:InvalidateLayout() dirty[self] = true end function P:InvalidateParent() if self.parent then dirty[self.parent] = true end end
local function dock(p)
    local x, y, r, b = p.pad[1], p.pad[2], p.w - p.pad[3], p.h - p.pad[4] local fill = {}
    for _, c in ipairs(p.children) do if c.visible and c.dock ~= NODOCK then
        if c.dock == FILL then fill[#fill + 1] = c
        elseif c.dock == LEFT then c.x, c.y = x, y c:SetSize(c.w, b - y) x = x + c.w
        elseif c.dock == RIGHT then r = r - c.w c.x, c.y = r, y c:SetSize(c.w, b - y)
        elseif c.dock == TOP then c.x, c.y = x, y c:SetSize(r - x, c.h) y = y + c.h end
    end end
    for _, c in ipairs(fill) do c.x, c.y = x, y c:SetSize(r - x, b - y) end
end
local function layout()
    for turn = 1, 60 do
        local now = dirty dirty = {} if not next(now) then return end
        for p in pairs(now) do dock(p) if p.PerformLayout then p:PerformLayout(p.w, p.h) end dock(p) end
        if turn == 60 then error("the layout never comes to rest") end
    end
end
-- What an add-on such as GUI Scaler does, once, some time after the page was built.
local function enlarge(p) p.font = "Big" p:SetSize(p.w * 2, p.h * 2) p:InvalidateLayout() for _, c in ipairs(p.children) do enlarge(c) end end
local function sizeToChildren(p) local b = 0 for _, c in ipairs(p.children) do if c.visible then b = math.max(b, c.y + c.h) end end p:SetTall(b) end

local page = panel(nil, 274, 4000)
local function row() local r = panel(page) r.dock = TOP r.pad = {10, 10, 10, 0} r.PerformLayout = sizeToChildren return r end
local function slider(text) local r = row() local s = panel(r, 64, 32) s.dock = TOP s.TextArea = panel(s, 45) s.TextArea.dock = RIGHT s.Slider = panel(s) s.Slider.dock = FILL s.Label = panel(s) s.Label.dock = LEFT s.Label.text = text s.PerformLayout = function(c) c.Label:SetWide(c:GetWide() / 2.4) end return s end
local function choice(text) local r = row() local l = panel(r, 100, 20) l.dock = LEFT l.text = text local c = panel(r, 64, 22) c.dock = FILL return c, l end
local function button(text) local r = row() local b = panel(r, 64, 22) b.dock = TOP b.text = text return b end
local function read(p) return p.visible and #p:GetText() * FONTS[p.font] * .5 <= p.w end
include = function(path) return dofile(dir .. "/" .. path) end
local R = include("nativeloader/panel_rows.lua")
eq(include("nativeloader/panel_rows.lua"), R, "one module")
local function wide(w) page:SetWide(w) dirty[page] = true layout() end

local S = {}
S.slider = function()
    local game, s, bare = slider("Strength (%)"), slider("Strength (%)"), slider("") R.Slider(s) R.Slider(bare) layout()
    -- the column as the game opens it: the name is above, the track as long as the page allows
    assert(game.Slider.w < 110, "the game's own track: " .. game.Slider.w) assert(s.Slider.w > 200, "a track to pull: " .. s.Slider.w) assert(read(s.Label), "the name") assert(s.Label.y + s.Label.h <= s.Slider.y, "above the track") eq(s.TextArea.x, s.w - 45, "the number at its end")
    eq(s.h, s.Slider.y + s.Slider.h, "nothing is cut") eq(bare.Label.h, 0, "no room for a name that is not there") assert(bare.Slider.w > 200 and bare.Slider.y == 0, "a track over the whole width")
    -- an add-on doubles the letters: the game has no track left, ours has
    enlarge(page) wide(274) assert(game.Slider.w < 70, "the game's: " .. game.Slider.w) assert(not read(game.Label), "nor does it show the name") assert(s.Slider.w > 150, "still a track: " .. s.Slider.w) assert(read(s.Label), "still its name: " .. s.Label.w) assert(s.Label.h >= 26 and s.h == s.Slider.y + s.Slider.h, "room for the letters") eq(s.TextArea.w, 90, "and the number")
    -- dragged wide: exactly the game's row; and narrow again
    wide(1200) for _, part in ipairs({"Label", "Slider", "TextArea"}) do for _, k in ipairs({"x", "y", "w", "h", "visible"}) do eq(s[part][k], game[part][k], part .. "." .. k .. " with room") end end eq(s.h, game.h, "its height") eq(bare.Label.visible, true, "tracks begin below each other") eq(bare.Slider.x, game.Slider.x, "in one line")
    wide(274) assert(s.Slider.w > 150 and s.Label.y == 0, "narrow again") wide(1200) eq(s.h, game.h, "and back")
end
S.knob = function()
    -- The game's slider keeps the part that reads its setting inside its label (dnumslider.lua: Scratch), and only what is seen thinks.
    local setting = 100
    local function think(p) if not p.visible then return end if p.Think then p:Think() end for _, c in ipairs(p.children) do think(c) end end
    local all = {} for i, text in ipairs({"", "Strength (%)", "A name that is wider than the whole column"}) do local s = slider(text) panel(s.Label).Think = function() s.knob = setting end all[i] = R.Slider(s) end
    local function look(at) wide(at) setting = setting + 1 think(page) for i, s in ipairs(all) do eq(s.knob, setting, "the knob of slider " .. i .. " at " .. at) end end
    for _, at in ipairs({274, 304, 604, 1200, 274}) do look(at) end enlarge(page) for _, at in ipairs({274, 1200, 274}) do look(at) end
end
S.steady = function()
    -- a scroll bar comes and goes with the page's height: the rows must not change with it, or the page would jump
    local s = slider("Strength (%)") R.Slider(s) for _, w in ipairs({304, 274, 289, 304}) do wide(w) eq(s.Label.y, 0, "above at " .. w) assert(s.Slider.y > 0, "the track below at " .. w) end
end
S.wide = function()
    -- where there is room from the start nothing is touched, with small letters and large ones
    wide(604) local game, s = slider("Strength (%)"), slider("Strength (%)") R.Slider(s) local c0, l0 = choice("Water type") local c, l = choice("Water type") R.Choice(c, l) local b0, b = button("Open RTX Water"), button("Open RTX Water") R.Button(b) layout()
    local function same(a, z, why) for _, k in ipairs({"x", "w", "h", "visible", "text"}) do eq(z[k], a[k], why .. "." .. k) end end
    local function all(at) same(game, s, "slider " .. at) for _, part in ipairs({"Label", "Slider", "TextArea"}) do same(game[part], s[part], part .. at) end same(c0, c, "choice " .. at) same(l0, l, "its name " .. at) same(c0.parent, c.parent, "row " .. at) same(b0, b, "button " .. at) end
    all("at first") wide(900) all("wider") enlarge(page) wide(900) all("with large letters")
    -- a column dragged to 760 pixels, letters doubled, with a scroll bar and without
    wide(604) all("at 760") wide(574) all("at 760 with a scroll bar")
end
S.choice = function()
    local g, gl = choice("Water type") local c, l = choice("Water type") local c2, l2 = choice("") local a, z = R.Choice(c, l) eq(a, c, "both come back") eq(z, l, "both") R.Choice(c2, l2) layout()
    -- a list whose longest entry does not fit beside its name has it above, also with small letters
    local c3, l3 = choice("Waves") c3.Choices = {"Calm", "Calm, as flat as a mirror under the sky"} R.Choice(c3, l3) layout() eq(c3.w, 254, "room for the longest entry") assert(l3.y + l3.h <= c3.y, "its name above")
    -- small letters: there is room for both beside each other, as the game has them; large ones: the name above, the choice as wide as the page
    eq(c.w, g.w, "the game's row") assert(c.w >= 130 and read(l), "of use") enlarge(page) wide(274) assert(g.w < 60, "the game's: " .. g.w)
    eq(c.w, c.parent.w - 20, "as wide as the page") assert(read(l) and l.y + l.h <= c.y, "its name above") assert(c.h >= FONTS[c.font], "room for what is chosen") eq(l2.visible, false, "no name, no gap") eq(c2.y, 10, "at the top") assert(c.parent.h >= c.y + c.h, "nothing is cut")
    wide(200) assert(c.w == 180 and read(l), "narrower still")
end
S.back = function()
    -- a choice that was narrow and gets room again: the game's row
    local g, gl = choice("Water type") local c, l = choice("Water type") wide(604) R.Choice(c, l) layout() wide(200) eq(c.w, 180, "narrow") wide(604) for _, k in ipairs({"x", "y", "w", "h"}) do eq(c[k], g[k], "with room " .. k) eq(l[k], gl[k], "its name " .. k) end eq(c.parent.h, g.parent.h, "the row")
end
S.button = function()
    local short, long = button("Open RTX Water"), button("Open Dynamic Ragdoll Collision Joint") R.Button(short) R.Button(long) layout()
    eq(short.text, "Open RTX Water", "one line") eq(short.h, 22, "as it was") eq(long.text, "Open Dynamic Ragdoll Collision Joint", "fits with small letters") enlarge(page) wide(274)
    local most = 0 for line in (long.text .. "\n"):gmatch("(.-)\n") do most = math.max(most, #line * 13) end assert(long.text:find("\n"), "two lines") assert(most <= long.w, "each fits: " .. most) assert(long.h >= 2 * 26, "both are seen") eq(long.text:gsub("\n", " "), "Open Dynamic Ragdoll Collision Joint", "no word is lost")
    -- other words while it is narrow (a counter, another language), and room again
    long:SetText("Open Life and Feelings") layout() eq(long.text:gsub("\n", " "), "Open Life and Feelings", "new words") long:SetText("Open Dynamic Ragdoll Collision Joint") layout() wide(1200) eq(long.text, "Open Dynamic Ragdoll Collision Joint", "one line again") eq(long.h, 44, "and its height")
end
S.field = function()
    -- a name with a text field beside it, as DForm:TextEntry makes them: the game leaves the field nothing in the narrow column
    local c0 = choice("Background") local c, l = choice("Background") R.Choice(c, l) enlarge(page) wide(274)
    assert(c0.w < 60, "the game's own field: " .. c0.w) assert(c.w > 200, "a field to write in: " .. c.w) assert(read(l) and l.y + l.h <= c.y, "its name above") assert(c.h >= FONTS[c.font], "high enough")
    -- where there is room it stays where it is, whatever somebody writes into it
    wide(1200) eq(l.y, c.y, "beside its name") for n = 1, 60, 7 do c:SetText(string.rep("x", n)) layout() wide(1200) eq(l.y, c.y, "while typing " .. n) end
    wide(274) assert(c.w > 200, "narrow again")
end
S.list = function()
    -- a list with columns: its lines are 17 high in the game, whatever letters an add-on brings
    local now = 0 RealTime = function() return now end local r = row() local list = panel(r, 254, 360) local data, head, dirt = 17, 16, 0
    list.GetDataHeight = function() return data end list.SetDataHeight = function(_, h) data = h end list.GetHeaderHeight = function() return head end list.SetHeaderHeight = function(_, h) head = h end list.SetDirty = function() dirt = dirt + 1 end
    local thought = 0 list.Think = function() thought = thought + 1 end eq(R.List(list), list, "the list") list:Think() eq(data .. " " .. head .. " " .. dirt, "17 16 0", "empty: as the game has it")
    local column, line = {Header = panel(list)}, {Columns = {panel(list)}} list.Columns, list.Lines = {column}, {[7] = line} local function look(seconds) now = now + seconds list:Think() end
    look(1) eq(data .. " " .. head .. " " .. dirt, "17 16 0", "the game's letters: nothing is touched") line.Columns[1].font, column.Header.font = "Big", "Big" look(.1) eq(data, 17, "not at every frame") look(1) eq(data .. " " .. head .. " " .. dirt, "30 29 1", "larger letters") look(1) eq(dirt, 1, "once")
    line.Columns[1].font, column.Header.font = "DermaDefault", "DermaDefault" look(1) eq(data .. " " .. head, "17 16", "and back") eq(thought, 6, "its own thinking goes on") list.Lines = {} look(1) eq(data, 17, "without a line")
    local bare = panel(r) eq(R.List(bare), bare, "nothing for what is no list") eq(bare.Think, nil, "and nothing hangs on it")
end
S.several = function()
    -- five small buttons in a row: beside each other where they can be read, else in lines, as high as their letters
    local r = row() local five = panel(r, 64, 22) five.dock = TOP five.GetChildren = function(p) return p.children end local b = {} for i, t in ipairs({"Sunrise", "Morning", "Noon", "Sunset", "Night"}) do b[i] = panel(five) b[i].text = t end R.Several(five)
    local function look(at, lines) wide(at) local bottoms = {} for i, x in ipairs(b) do assert(read(x), x.text .. " at " .. at) assert(x.h >= FONTS[x.font], "high enough at " .. at) assert(x.x + x.w <= five.w, "inside at " .. at) bottoms[x.y] = true for k = 1, i - 1 do local o = b[k] assert(o.y ~= x.y or o.x + o.w <= x.x or x.x + x.w <= o.x, "not over each other") end end
        local n = 0 for _ in pairs(bottoms) do n = n + 1 end eq(n, lines, "lines at " .. at) eq(five.h, b[5].y + b[5].h, "nothing is cut at " .. at) end
    look(604, 1) eq(b[1].h, 22, "the game's height") look(274, 2) enlarge(page) look(274, 3) look(604, 1) look(274, 3)
end
S.strange = function()
    -- controls that are not what they seem are left alone
    local t = {} eq(R.Slider(t), t, "no parts") eq(R.Choice(t, nil), t, "no name") eq(R.Button(t), t, "no words")
end
assert(S[scenario], "no such scenario")()
print("PASS " .. scenario)
