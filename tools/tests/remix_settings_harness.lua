-- Exercise the menu's persistence boundary without needing the game or a GPU.
-- body_default: the RTX fixes' own default for rtx_pseudoplayer (cl_rtx_misc.lua), read by the runner.
local menu, scenario, body_default = ...
local archive, callbacks, commands, hooks, delayed = {}, {}, {}, {}, {}
local writes, pending, panels, registered = {}, {}, {}, {}
local runtime = { ["rtx.tonemap.psycho17.purityScale"] = "1.37" }
local prefix = "nativeloader_remix_"
local SHADOW = "rtx.playerModel.enablePrimaryShadows"
if scenario == "player_shadow" then runtime[SHADOW] = "False" end -- turned off in Alt+X and saved
if scenario == "legacy" then
    archive[prefix .. "colour_purity"] = "0.000000"
    archive[prefix .. "sky_brightness"] = "0.000000"
    archive[prefix .. "max_bounces"] = "0"
    archive[prefix .. "graphics_preset"] = "3"
    archive[prefix .. "fog"] = "heavyFog"
end
local older = scenario == "older host" or scenario == "viewed host"
local guest = scenario == "matching guest" or scenario == "verified only" or older
if scenario == "replay" or guest then
    archive[prefix .. "reapply"] = "1"
    archive[prefix .. "colour_purity_enabled"] = "1"
    archive[prefix .. "colour_purity"] = "0"
    archive[prefix .. "sky_brightness_enabled"] = "1"
    archive[prefix .. "sky_brightness"] = "0"
    archive[prefix .. "max_bounces_enabled"] = "1"
    archive[prefix .. "max_bounces"] = "6"
end
local function cv(name)
    return {
        GetString = function() return archive[name] end,
        GetBool = function() return (tonumber(archive[name]) or 0) ~= 0 end,
    }
end
function CreateClientConVar(name, default)
    if archive[name] == nil then archive[name] = tostring(default) end
    return cv(name)
end
GetConVar = cv
function RunConsoleCommand(name, value) pending[#pending + 1] = {name, value} end
local function flush()
    while #pending > 0 do
        local next = table.remove(pending, 1)
        if commands[next[1]] then commands[next[1]]() else
            local old = archive[next[1]]
            archive[next[1]] = tostring(next[2])
            if old ~= archive[next[1]] then
                for _, callback in pairs(callbacks[next[1]] or {}) do callback(next[1], old, archive[next[1]]) end
            end
        end
    end
end
cvars = {AddChangeCallback = function(name, fn, id)
    callbacks[name] = callbacks[name] or {} callbacks[name][id] = fn
end}
concommand = {Add = function(name, fn) commands[name] = fn end}
hook = {Add = function(event, name, fn)
    hooks[event] = hooks[event] or {} hooks[event][name] = fn
end}
timer = {Simple = function(_, fn) delayed[#delayed + 1] = fn end}
spawnmenu = {
    AddToolMenuOption = function(tab, category, id, label, _, _, build)
        panels[id] = build
        registered[#registered + 1] = {tab = tab, category = category, id = id, label = label}
    end,
    AddToolTab = function() end, AddToolCategory = function() end,
}
istable = function(value) return type(value) == "table" end
isfunction = function(value) return type(value) == "function" end
tobool = function(value) return value == "1" end
math.Clamp = function(value, lo, hi) return math.max(lo, math.min(hi, value)) end
math.Round = function(value, decimals) local scale = 10 ^ decimals return math.floor(value * scale + 0.5) / scale end
local i18n = {L = function(s) return s end, N = function(s) return s end, PreparePanel = function() end}
include = function() return i18n end
RemixConfig = {SetConfigVariable = function(key, value)
    writes[#writes + 1] = {key, value} runtime[key] = value return true
end, GetConfigVariable = function() error("The file-only getter is not a live readout") end}
local function boot()
    -- The RTX fixes create rtx_pseudoplayer first (autorun/cl_rtx.lua includes cl_rtx_misc.lua before
    -- GMod runs autorun/client), so the menu runs with their default, as in the game.
    CreateClientConVar("rtx_pseudoplayer", assert(body_default, "the fixes' rtx_pseudoplayer default"), true, false)
    if older then
        -- Before pull request 100 the menu did not say that it is ready. In the server view it has globals of its own.
        local file = assert(io.open(menu, "rb"))
        local text, said = file:read("*a"):gsub("\nNativeLoaderRemixMenuReady = true", "")
        file:close()
        assert(said == 1)
        setfenv(assert(loadstring(text)), scenario == "viewed host" and setmetatable({}, { __index = _G }) or _G)()
    elseif scenario ~= "verified only" then dofile(menu) end
    if guest then
        -- The verified replay can see the normal menu. Its hooks have their own ids.
        local env = setmetatable({ NATIVELOADER_VERIFIED_MULTIPLAYER = true }, { __index = _G })
        env.hook = { GetTable = function() return hooks end, Add = function(event, name, fn) hook.Add(event, "verified." .. name, fn) end }
        setfenv(assert(loadfile(menu)), env)()
    end
    if scenario == "viewed host" then
        assert(hooks.PopulateToolMenu["verified.nativeloader_menu"], "a menu that cannot reach Remix kept the working one out")
        print("PASS " .. scenario)
        os.exit(0)
    end
    for _, fn in pairs(hooks.PopulateToolMenu) do fn() end
    for _, fn in pairs(hooks.InitPostEntity) do fn() end
    local timers = delayed delayed = {}
    for _, fn in ipairs(timers) do fn() end
end
local function panel(build)
    local result = {sliders = {}, boxes = {}, combos = {}}
    function result:Help() end
    result.ControlHelp, result.Button = result.Help, result.Help
    function result:CheckBox(_, name) self.boxes[name] = true return {} end
    function result:ComboBox(_, name) self.combos[name] = true return {AddChoice = function() end} end
    function result:NumSlider(label, name)
        assert(name == nil, "Numeric controls must not bind to an empty ConVar")
        local widget = {}
        function widget:SetValue(value)
            self.value = value
            if self.OnValueChanged then self:OnValueChanged(value) end
        end
        function widget:SetEnabled(active) self.active = active end
        self.sliders[label] = widget
        return widget
    end
    local draw = build or panels.nativeloader_remix
    draw(result)
    flush()
    return result
end
local function command(key, value) RunConsoleCommand(prefix .. key, value) flush() end
boot()
if guest then
    local function once()
        local n = 0
        for _, entry in ipairs(registered) do if entry.id == "nativeloader_start" then n = n + 1 end end
        assert(n == 1, "menu registrations " .. n)
    end
    once()
    registered = {}
    for _, fn in pairs(hooks.PopulateToolMenu) do fn() end
    once()
    local counts = {}
    for _, w in ipairs(writes) do counts[w[1]] = (counts[w[1]] or 0) + 1 end
    assert(counts[SHADOW] == 1 and counts["rtx.pathMaxBounces"] == 1, "replayed a saved choice twice")
end
if scenario == "replay" or guest then
    assert(runtime["rtx.tonemap.psycho17.purityScale"] == "0", "Intentional zero was not replayed")
    assert(runtime["rtx.skyBrightness"] == "0" and runtime["rtx.pathMaxBounces"] == "6")
    assert(runtime[SHADOW] == "True", "Opt-in replay did not request the body's shadow")
else
    -- With the fixes' default (the body on), a fresh start must not write the player shadow either.
    assert(#writes == 0, "Startup overwrote Remix's saved values")
end
local before = #writes
local ui = panel()
for i = 1, 20 do
    for _, widget in pairs(ui.sliders) do widget:Think() end
    panel()
end
assert(#writes == before, "Opening or synchronizing the panel changed Remix")
if scenario == "legacy" then
    assert(archive[prefix .. "colour_purity"] == "0.000000", "Legacy value was destroyed")
    assert(hooks.NativeLoaderRemixFogOverride.nativeloader_menu() == false, "Dormant fog override suppressed weather")
elseif scenario == "edit" or scenario == "restart" then
    command("colour_purity_enabled", "1")
    assert(runtime["rtx.tonemap.psycho17.purityScale"] == "1", "Explicit selection did not apply draft default")
    ui.sliders["Tone map colour purity"]:OnValueChanged(0)
    flush()
    assert(runtime["rtx.tonemap.psycho17.purityScale"] == "0", "Intentional slider zero lost")
    if scenario == "restart" then
        -- Model an Alt+X edit and Save after the GMod edit, then a new session.
        runtime["rtx.tonemap.psycho17.purityScale"] = "1.61"
        before = #writes
        boot()
        panel()
        assert(#writes == before and runtime["rtx.tonemap.psycho17.purityScale"] == "1.61", "Stale panel value beat native Save")
    end
elseif scenario == "bounce_defaults" then
    command("max_bounces_enabled", "1")
    assert(runtime["rtx.pathMaxBounces"] == "12", "Fresh explicit override must start at twelve")
    before = #writes command("max_bounces", "16") panel()
    assert(#writes == before, "Unsupported sixteen-bounce override reached Remix")
    command("max_bounces", "8")
    assert(runtime["rtx.pathMaxBounces"] == "8", "An intentional saved override must remain authoritative")
elseif scenario == "invalid" then
    command("colour_purity_enabled", "1")
    for _, value in ipairs({"nan", "inf", "-1", "6", "not a number", ""}) do
        before = #writes command("colour_purity", value) panel()
        assert(#writes == before, "Invalid number reached Remix: " .. value)
    end
    before = #writes command("graphics_preset", "not a preset") command("post_effects", "banana")
    assert(#writes == before, "Invalid choice reached Remix")
    for _, tier in ipairs({"0", "1", "2", "3", "4"}) do
        command("fsr_quality", tier)
        assert(runtime["rtx.fsr.preset"] == tier, "FSR setting lost")
    end
    before = #writes command("fsr_quality", "5") command("fsr_quality", "-1")
    assert(#writes == before, "unsupported FSR preset")
elseif scenario == "player_shadow" then
    assert(archive.rtx_pseudoplayer == "1" and runtime[SHADOW] == "False", "Startup turned a saved shadow back on")
    before = #writes
    RunConsoleCommand("rtx_pseudoplayer", "0") flush()
    assert(#writes == before, "Turning the body off wrote Remix")
    RunConsoleCommand("rtx_pseudoplayer", "1") flush()
    assert(runtime[SHADOW] == "True" and #writes == before + 1, "Turning the body on did not request its shadow")
    -- Off again in Alt+X and saved: the next session keeps it.
    runtime[SHADOW] = "False"
    before = #writes
    boot()
    assert(#writes == before and runtime[SHADOW] == "False", "A new session overrode the saved shadow")
elseif scenario == "rendering_pages" then
    -- The user's request of 2026-12-14: the eye-white settings are a page of their own, Rendering > Eye whites,
    -- beside Model outlines, which keeps its other settings. Same controls, settings and command as before.
    local function page(id)
        local controls = {}
        local result = {}
        function result:CheckBox(label, name) controls[#controls + 1] = {"box", label, name} return {} end
        function result:NumSlider(label, name, lo, hi, places)
            controls[#controls + 1] = {"slider", label, name, lo, hi, places} return {}
        end
        function result:Button(label, name) controls[#controls + 1] = {"button", label, name} return {} end
        function result:ControlHelp(text) controls[#controls + 1] = {"help", text} return {} end
        function result:Help(text) controls[#controls + 1] = {"help", text} return {} end
        assert(panels[id], "no page " .. id)
        panels[id](result)
        flush()
        return controls
    end
    local function place(id)
        for i, entry in ipairs(registered) do if entry.id == id then return i, entry end end
    end
    local outlines_at, outlines = place("nativeloader_model_layers")
    local eyes_at, eyes = place("nativeloader_eye_white_settings")
    assert(outlines and outlines.tab == "RTX Remix" and outlines.category == "Rendering" and outlines.label == "Model outlines")
    assert(eyes and eyes.tab == "RTX Remix" and eyes.category == "Rendering" and eyes.label == "Eye whites",
        "the eye-white settings have no page of their own in Rendering")
    assert(eyes_at == outlines_at + 1, "the Eye whites page is registered right after Model outlines")
    before = #writes
    local archived = {}
    for name, value in pairs(archive) do archived[name] = value end
    -- Model outlines: its five settings, each with its help line, and no eye-white control. The fifth, Recalculate
    -- normals for RTX, sat in the Model Hotloader's window until the user's request of 2026-12-22.
    local names = {}
    local outline_controls = page("nativeloader_model_layers")
    for i, control in ipairs(outline_controls) do
        if control[1] ~= "help" then
            names[#names + 1] = control[1] .. ":" .. tostring(control[3])
            assert(outline_controls[i + 1] and outline_controls[i + 1][1] == "help", control[2] .. " has no help line")
        end
    end
    assert(table.concat(names, " ") == "box:nativeloader_ignore_outlines box:rtx_topbr_game_maps "
        .. "box:nativeloader_hide_painted_shadows box:nativeloader_solid_hair box:nativeloader_imported_model_normals",
        "Model outlines: " .. table.concat(names, " "))
    -- Eye whites: the switch, the brightness slider and the chooser's button, in that order, each with its help.
    local eye = page("nativeloader_eye_white_settings")
    assert(#eye == 5, "Eye whites holds " .. #eye .. " controls")
    assert(eye[1][1] == "box" and eye[1][2] == "Steady eye whites for imported characters" and eye[1][3] == "nativeloader_eye_whites")
    assert(eye[2][1] == "help" and eye[2][2]:find("choose them yourself below", 1, true), "the switch's help names the chooser below")
    assert(eye[3][1] == "slider" and eye[3][2] == "Eye-white brightness" and eye[3][3] == "nativeloader_eye_white_brightness"
        and eye[3][4] == 0 and eye[3][5] == 200 and eye[3][6] == 0, "the brightness slider keeps its setting and range")
    assert(eye[4][1] == "help" and eye[4][2]:find("100 is the tuned default", 1, true))
    assert(eye[5][1] == "button" and eye[5][2] == "Choose eye-white materials" and eye[5][3] == "nativeloader_eye_white_materials")
    -- Opening the pages changes nothing.
    assert(#writes == before, "opening Model outlines or Eye whites wrote Remix")
    for name, value in pairs(archive) do assert(archived[name] == value, "opening a page changed " .. name) end
elseif scenario == "renderer" then
    -- The switch at the top of Start here and of Common Remix settings, with a controller's answers set by hand.
    assert(ui.boxes.nativeloader_rtx == nil, "a switch without a controller")
    IsValid, i18n.languages = function(v) return v ~= nil end, {}
    ScrW, ScrH = function() return 1920 end, function() return 1080 end
    local clock, answer, why, seconds, msaa, family, observed = 0, {}, nil, nil, false, false, false
    RealTime = function() return clock end
    archive.nativeloader_rtx = "1"
    NativeLoaderRenderer = {
        profiles = true,
        status = function() return unpack(answer) end,
        waiting = function() return why, seconds end,
        msaa = function() return msaa end,
    }
    nlengineguard = { SourceShadersV1 = function() return family, observed end }
    local function build(id)
        local page = {boxes = {}, combos = {}, help = {}, buttons = {}, writes = 0}
        function page:Help(text)
            local widget = {text = text}
            function widget:SetText(value) self.text = value page.writes = page.writes + 1 end
            function widget:SizeToContentsY() end
            page.help[#page.help + 1] = widget
            return widget
        end
        page.ControlHelp = page.Help
        function page:Button(_, name) self.buttons[name] = true return {} end
        function page:CheckBox(_, name) self.boxes[name] = true return {} end
        function page:ComboBox(_, name) self.combos[name] = true return {AddChoice = function() end} end
        function page:NumSlider() return {SetValue = function() end, SetEnabled = function() end} end
        panels[id](page)
        flush()
        for _, widget in ipairs(page.help) do if widget.Think then page.line = widget end end
        function page:look() clock = clock + 0.3 self.line:Think() return self.line.text end
        return page
    end
    local function rtx() answer = {false, false, 0, 0, "", ""} archive.nativeloader_rtx, family, observed = "1", false, false end
    local function source() answer = {true, true, 1280, 720, "DLSS", "FSR"} archive.nativeloader_rtx, family, observed = "0", true, true end
    for _, id in ipairs({"nativeloader_start", "nativeloader_remix"}) do
        local page = build(id)
        assert(page.boxes.nativeloader_rtx and page.line, "no switch on " .. id)
        assert(page.help[1].text:find("a few seconds, longer with many add-ons", 1, true), "the freeze is not mentioned")
        rtx()
        assert(page:look() == "RTX Remix  |  1920 x 1080", page.line.text)
        -- Drawn again only when it changes, and read four times a second at most.
        local count = page.writes
        for _ = 1, 5 do page:look() end
        source() page.line:Think()
        assert(page.writes == count, "the line is written without a change")
        assert(page:look() == "Source lighting  |  SM 3.0  |  1280 x 720  >  1920 x 1080  |  DLSS  |  FSR 3 FG", page.line.text)
        answer = {true, true, 1920, 1080, "FSR", "DLSS-G"} observed = false
        assert(page:look() == "Source lighting  |  DX9  |  1920 x 1080  |  FSR  |  DLSS-G", page.line.text)
        -- On its way: the renderer, the materials or both have not followed the choice yet.
        archive.nativeloader_rtx = "1"
        assert(page:look() == "Switching renderer...")
        archive.nativeloader_rtx, family = "0", false
        assert(page:look() == "Switching renderer...")
        source() answer[1] = false
        assert(page:look() == "Switching renderer...")
        -- Or it cannot follow it now, and the line says why.
        source() archive.nativeloader_rtx, why, seconds = "1", "server", 17
        assert(page:look():find("20 seconds between two switches", 1, true) and page.line.text:find("comes in 17 s", 1, true), page.line.text)
        rtx() archive.nativeloader_rtx, why = "0", "poster"
        assert(page:look():find("when the poster is finished", 1, true), page.line.text)
        why = nil
        source() answer = {true, true, 0, 0, "", ""} msaa = true
        assert(page:look():find("^Source lighting  |  SM 3.0\nMSAA is on, so DLSS, FSR and frame generation cannot work"), page.line.text)
        msaa = false
        rtx() NLVR = {}
        assert(page:look() == "RTX Remix  |  1920 x 1080\nVR always uses RTX path tracing.", page.line.text)
        NLVR = nil
        -- A host with an older package: the guest runs its controller, which cannot say why and never asks for Source's
        -- shaders. The guard is this computer's own and answers for ever that they are not there.
        local waiting, sharp = NativeLoaderRenderer.waiting, NativeLoaderRenderer.msaa
        NativeLoaderRenderer.waiting, NativeLoaderRenderer.msaa = nil, nil
        source() family, observed = false, false
        assert(page:look() == "Source lighting  |  1280 x 720  >  1920 x 1080  |  DLSS  |  FSR 3 FG", page.line.text)
        NativeLoaderRenderer.waiting, NativeLoaderRenderer.msaa = waiting, sharp
        rtx()
        -- A start in which the guard may not give the game Source's shaders. RTX works as always at level 80. Where an update
        -- of the game kept the guard from its other work too, the device's own level is left and nothing is path traced.
        local guard, level = nlengineguard, 80
        nlengineguard = {}
        NativeLoaderDXLevel = { real = function() return level end }
        assert(page:look() == "RTX Remix  |  1920 x 1080", page.line.text)
        level = 95
        assert(page:look() == "RTX Remix needs one restart\nGarry's Mod was updated, and the picture is not path traced yet. "
            .. "Quit the game and start it once more.", page.line.text)
        nlengineguard = guard
        assert(page:look() == "RTX Remix  |  1920 x 1080", "the notice in a start whose guard works")
        NativeLoaderDXLevel = nil
        local own = page.combos.nativeloader_source_upscaler and page.combos.nativeloader_source_quality
            and page.combos.nativeloader_source_frame_generation and page.buttons.nativeloader_source_reset
        assert((own ~= nil and own ~= false) == (id == "nativeloader_remix"), "the Source choices on " .. id)
        if own then
            local all = {}
            for _, widget in ipairs(page.help) do all[#all + 1] = tostring(widget.text) end
            all = table.concat(all, "\n")
            assert(all:find("TAA-U, XeSS, NIS or no upscaler, Source has none", 1, true), "what Follow RTX leaves out")
        end
    end
    NativeLoaderRenderer.profiles = false
    assert(not build("nativeloader_remix").combos.nativeloader_source_upscaler, "Source choices without the module for them")
    assert(#writes == before, "the switch wrote Remix")
elseif scenario == "post" then
    local post = assert(panels.nativeloader_remix_post)
    local fx = panel(post)
    for _ = 1, 5 do
        panel(post)
        for _, slider in pairs(fx.sliders) do slider:Think() end
    end
    assert(#writes == before and not fx.sliders["Blur radius"].active)
    for name, key in pairs({post_effects="rtx.postfx.enable", lens_flare="rtx.postfx.enableLensFlare",
        dof="rtx.postfx.enableDepthOfField", dof_auto="rtx.postfx.depthOfFieldAutoFocus",
        motion_blur="rtx.postfx.enableMotionBlur", fringe="rtx.postfx.enableChromaticAberration",
        vignette="rtx.postfx.enableVignette", bloom="rtx.bloom.enable"}) do
        assert(fx.combos[prefix .. name], name)
        command(name, "1") assert(runtime[key] == "True", key)
        command(name, "0") assert(runtime[key] == "False", key)
        before = #writes command(name, "wrong") assert(#writes == before)
    end
    for _, opt in ipairs({
        {"Blur radius","dof_radius","rtx.postfx.depthOfFieldRadius",6,16},
        {"Focus distance","dof_distance","rtx.postfx.depthOfFieldFocusDistance",128,8192},
        {"Shutter time","shutter","rtx.postfx.exposureFraction",.4,1},
        {"Glow strength","bloom_strength","rtx.bloom.burnIntensity",1,5},
        {"Edge darkness","vignette_strength","rtx.postfx.vignetteIntensity",.6,1},
    }) do
        local slider = assert(fx.sliders[opt[1]])
        slider:OnValueChanged(5) flush() assert(runtime[opt[3]] == nil)
        command(opt[2] .. "_enabled", "1")
        slider:Think()
        assert(slider.active and tonumber(runtime[opt[3]]) == opt[4])
        slider:OnValueChanged(10000) flush() assert(tonumber(runtime[opt[3]]) == opt[5])
        before = #writes command(opt[2], "-8") assert(#writes == before)
    end
    command("graphics_preset", "2") command("reapply", "1") command("dof", "1")
    before = #writes
    commands.nativeloader_remix_reset_post() flush()
    assert(#writes == before and archive[prefix .. "dof"] == "" and archive[prefix .. "dof_radius_enabled"] == "0")
    assert(archive[prefix .. "reapply"] == "1" and archive[prefix .. "graphics_preset"] == "2")
elseif scenario == "start_order" then
    IsValid = function(v) return type(v) == "table" and not v.invalid end
    local function button(id, caption)
        return {Name = id, Text = caption, z = 0, SetZPos = function(self, value) self.z = value end}
    end
    local function group(children)
        local header = button(nil, "category")
        table.insert(children, 1, header)
        return {Header=header, GetChildren=function() return children end,
            UpdateAltLines=function(self) self.striped=true end,
            InvalidateLayout=function(self) self.laidOut=true end}
    end
    local first = button("nativeloader_start", "Start here")
    local other = button("nativeloader_effects", "New effects")
    local unrelated = button("third_party", "Another tool")
    local group1 = group({unrelated, other, first})
    local group2 = group({button("nativeloader_effects", "New effects")})
    local outside = group({button(first.Name,first.Text),button(other.Name,other.Text)})
    local rows = {group2,group1}
    local function panel(list)
        return {List={pnlCanvas={GetChildren=function() return list end}}}
    end
    local panels = {panel({outside}),panel(rows)}
    local menu = {GetToolMenu=function() return {GetToolPanel=function(_, index) return panels[index] end} end}
    spawnmenu.GetTools=function() return {{Name="Utilities"},{Name="RTX Remix"}} end
    local create = hooks.SpawnMenuCreated.nativeloader_menu
    create(nil) create({}) create(menu) create(menu)
    assert(group1.Header.z < first.z and first.z < other.z and other.z < unrelated.z)
    assert(group1.laidOut and group1.striped and not group2.laidOut and not outside.laidOut)
    assert(first.Text == "Start here" and other.Text == "New effects" and unrelated.z == 0)
    local a,b = button(first.Name,"最初に"),button(other.Name,"新機能")
    rows[2]=group({a,b})
    create(menu)
    assert(rows[2].Header.z < a.z and a.z < b.z and a.Text == "最初に" and b.Text == "新機能")
    panels[2].List.pnlCanvas.invalid=true
    create(menu)
elseif scenario == "reset" then
    command("colour_purity_enabled", "1") command("colour_purity", "0") command("reapply", "1")
    before = #writes
    commands.nativeloader_remix_reset() flush()
    assert(archive[prefix .. "colour_purity"] == "" and archive[prefix .. "colour_purity_enabled"] == "0")
    assert(archive[prefix .. "reapply"] == "0" and #writes == before, "Reset sent a synthetic default")
end
print("PASS " .. scenario)
