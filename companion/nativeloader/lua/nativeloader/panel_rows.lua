-- Rows of a settings page in a narrow column. The spawn menu gives its right column 460 pixels on any screen, 274 of them to a page. The
-- game's slider gives 5/12 of its row to its name, then room for the number, and what is left to the track: some fifty pixels there, and next
-- to none where an add-on enlarges the letters of the menu for a 4K screen. Names were cut, sliders could not be moved, a choice showed two
-- letters.
--
-- So a row without room side by side puts its name above and gives the track, or the choice, the whole width; a button takes two lines. All
-- of it is reckoned in heights of the row's own letters, because such an add-on changes fonts and sizes after the page is built, and it is
-- asked again at each layout, because somebody may drag the column. A row with room is as the game makes it.
--
-- include("nativeloader/panel_rows.lua") returns {Slider, Choice, Button, List, Several}; i18n.PreparePanel calls the first four for each row it
-- makes, a page with several small buttons in one row the last.
-- Documented in panel_rows.lua.md beside this file.
if NATIVELOADER_PANEL_ROWS then return NATIVELOADER_PANEL_ROWS end
local R = {}
NATIVELOADER_PANEL_ROWS = R

local NAME = 5 / 12     -- of a slider's row, as the game has it
local TRACK = 8         -- a track, or a choice, needs this many letters' heights to be of use,
local LEAST = 130       -- and at least so many pixels: the menu's own width is below that with a scroll bar and without

local function size(font, text)
    surface.SetFont(font)
    return surface.GetTextSize(text)
end
-- The height of a line in this label's letters, and how much larger they are than the game's own.
local function letters(label)
    local font = label.GetFont and label:GetFont() or "DermaDefault"
    local _, height = size(font, "Ag")
    local _, own = size("DermaDefault", "Ag")
    return height, own > 0 and height / own or 1, font
end
local function tall(panel, height)
    height = math.ceil(height)
    if panel:GetTall() == height then return end
    panel:SetTall(height)
    panel:InvalidateParent()
end

-- A DNumSlider: Label, Slider and TextArea.
function R.Slider(control)
    local label, track, number = control.Label, control.Slider, control.TextArea
    if not (label and track and number and label.Dock and track.Dock and number.Dock) then return control end
    local beside, above, own, at = control.PerformLayout, false, nil, nil
    control.PerformLayout = function(self, w, h)
        w = w or self:GetWide()
        local line, scale, font = letters(label)
        local text = label:GetText() or ""
        local room = number:GetWide()
        local narrow = w * (1 - NAME) - room < math.max(TRACK * line, LEAST) or size(font, text) > w * NAME
        if narrow ~= above then
            above = narrow
            -- (its own height, for when there is room again; the letters may be larger by then)
            if narrow then own, at = self:GetTall(), scale else tall(self, own * scale / at) end
            label:Dock(narrow and NODOCK or LEFT)
            number:Dock(narrow and NODOCK or RIGHT)
            track:Dock(narrow and NODOCK or FILL)
        end
        if not narrow then return beside and beside(self, w, h) end
        -- (No height for a name that is not there, but never hide it: the part that reads the setting lies in it, dnumslider.lua's Scratch,
        -- and in what is hidden nothing thinks. The knob would stay where it was born.)
        local top, row = text ~= "" and math.ceil(line + 2 * scale) or 0, math.ceil(20 * scale)
        label:SetPos(0, 0)
        label:SetSize(w, top)
        track:SetPos(0, top)
        track:SetSize(math.max(w - room, 1), row)
        number:SetPos(w - room, top)
        number:SetSize(room, row)
        tall(self, top + row)
    end
    control:InvalidateLayout()
    return control
end

-- How wide the longest of a list's choices is, with its arrow. (A long list goes by the one that is shown.)
local function longest(control, font, scale)
    local list = control.Choices
    if not istable(list) or #list > 64 then list = { control:GetText() or "" } end
    if control.NativeLoaderMost and control.NativeLoaderMostOf == #list and control.NativeLoaderMostIn == font then return control.NativeLoaderMost end
    local most = 0
    for _, text in ipairs(list) do most = math.max(most, (size(font, tostring(text)))) end
    most = most + 28 * scale
    if list == control.Choices then control.NativeLoaderMost, control.NativeLoaderMostOf, control.NativeLoaderMostIn = most, #list, font end
    return most
end

-- A DComboBox and its name, two parts of a row that the form made for them; or a text field, or a key, and its name.
function R.Choice(control, label)
    local row = label and control.GetParent and control:GetParent()
    if not row or not label.Dock or not control.Dock or label:GetParent() ~= row then return control, label end
    local fit, above, own, at = row.PerformLayout, false, nil, nil
    row.PerformLayout = function(self, w, h)
        w = w or self:GetWide()
        local line, scale, font = letters(label)
        local text = label:GetText() or ""
        local room = w - 20 - 100 * scale
        -- (what stands in a text field must not move it while somebody types)
        local most = istable(control.Choices) and math.min(longest(control, font, scale), w - 20) or 0
        local narrow = room < math.max(TRACK * line, LEAST, most) or size(font, text) > 100 * scale
        if narrow ~= above then
            above = narrow
            label:Dock(narrow and TOP or LEFT)
            control:Dock(narrow and TOP or FILL)
            label:SetVisible(not narrow or text ~= "")
            if narrow then own, at = self:GetTall(), scale else
                label:SetWide(100 * scale)
                tall(self, own * scale / at)
            end
            -- (its height goes by where its parts lie: that is known after the next turn)
            return self:InvalidateLayout()
        end
        if narrow then
            label:SetTall(math.ceil(line + 2 * scale))
            control:SetTall(math.ceil(22 * scale))
        end
        if fit then return fit(self, w, h) end
    end
    row:InvalidateLayout()
    return control, label
end

-- Words of a text in lines no wider than width.
local function lines(text, font, width)
    local out, line = {}, nil
    for word in text:gmatch("%S+") do
        local longer = line and line .. " " .. word or word
        if line and size(font, longer) > width then
            out[#out + 1] = line
            line = word
        else
            line = longer
        end
    end
    out[#out + 1] = line
    return out
end
function R.Button(control)
    if not (control.GetText and control.SetText and control.GetTall) then return control end
    local layout, whole, shown = control.PerformLayout, control:GetText(), nil
    local more, own, at = false, nil, nil
    control.PerformLayout = function(self, w, h)
        w = w or self:GetWide()
        local text = self:GetText()
        -- (somebody gave it other words in between)
        if text ~= (shown or whole) then whole, shown = text, nil end
        local line, scale, font = letters(self)
        local broken = size(font, whole) > w - 8 * scale and lines(whole, font, w - 8 * scale) or { whole }
        local wanted = #broken > 1 and table.concat(broken, "\n") or whole
        if text ~= wanted then
            shown = wanted
            self:SetText(wanted)
        end
        if #broken > 1 then
            if not more then own, at = self:GetTall(), scale end
            tall(self, math.max(own * scale / at, #broken * line + 8 * scale))
        elseif more then
            tall(self, own * scale / at)
        end
        more = #broken > 1
        if layout then return layout(self, w, h) end
    end
    control:InvalidateLayout()
    return control
end

-- A DListView: its lines and its head as high as their letters. They may grow after it was laid out, and lines come and go: it looks twice a
-- second, while it is seen.
function R.List(list)
    if not (list.GetDataHeight and list.SetDataHeight and list.GetHeaderHeight and list.SetHeaderHeight and list.SetDirty) then return list end
    local think, data, head, nextLook = list.Think, list:GetDataHeight(), list:GetHeaderHeight(), 0
    list.Think = function(self)
        if think then think(self) end
        if RealTime() < nextLook then return end
        nextLook = RealTime() + 0.5
        local _, line = next(self.Lines or {})
        local cell, column = line and line.Columns and line.Columns[1], self.Columns and self.Columns[1]
        local lines = math.max(data, cell and (letters(cell)) + 4 or 0)
        local top = math.max(head, column and column.Header and (letters(column.Header)) + 3 or 0)
        if lines == self:GetDataHeight() and top == self:GetHeaderHeight() then return end
        self:SetDataHeight(lines)
        self:SetHeaderHeight(top)
        self:SetDirty(true)
        self:InvalidateLayout()
    end
    return list
end

-- A panel with small buttons: as many beside each other as can be read, and as high as their letters.
function R.Several(row)
    row.PerformLayout = function(self, w)
        local buttons = self:GetChildren()
        if #buttons == 0 then return end
        local widest, line = 0, 13
        for _, b in ipairs(buttons) do
            local tw, th = size(b.GetFont and b:GetFont() or "DermaDefault", b:GetText() or "")
            widest, line = math.max(widest, tw), math.max(line, th)
        end
        local columns = math.max(1, math.min(#buttons, math.floor((w + 4) / (widest + 8))))
        local width, height = math.floor((w - (columns - 1) * 4) / columns), line + 9
        for i, b in ipairs(buttons) do
            b:SetPos((i - 1) % columns * (width + 4), math.floor((i - 1) / columns) * (height + 4))
            b:SetSize(width, height)
        end
        tall(self, math.ceil(#buttons / columns) * (height + 4) - 4)
    end
    row:InvalidateLayout()
    return row
end
return R
