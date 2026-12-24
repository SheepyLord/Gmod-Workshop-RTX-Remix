-- RTX Remix's minimum specification, and GMod's own warnings in an RTX start (ADR 0335).
-- * GMod's Problems window (garrysmod/lua/menu/problems/problems.lua) warns about what an RTX start does on purpose: the
--   Remix runtime gives Source no shaders and no HDR (d3d9.shaderModel 0: Source draws fixed-function at DirectX level
--   80 and Remix path traces it), and the RTX package's session settings turn specular reflections and bump mapping off
--   and multicore rendering on. Those eight warnings are left out here, and two of them had a Quick fix that would undo
--   the RTX settings. A new RTX Remix tab in that window says so and lists what was left out.
-- * The tab also compares this computer with RTX Remix's minimum specification (as README.md's requirements). Below it,
--   the tab says the hardware is not supported and RTX Remix is expected to break, with a Dismiss button, and the
--   warning counts on the main menu's warning sign until it is dismissed; the window then opens on this tab (the user's
--   choice of 2026-11-29: the tab only, no card at start).
-- * ADR 0425: GMod's Texture detail below High (mat_picmip above 0) makes the game load every texture without the VTF
--   flag NOLOD at a smaller size, so the Remix hashes of the game's own textures change and RTX materials, the PBR of
--   maps, ToPBR and the texture categories no longer match; GMod's own Problems window says nothing about it. An RTX
--   start raises it to High for the session (the saved setting stays the player's) and the tab says so in one line;
--   where it could not, or the player chose a lower level, the tab warns as for the minimum specification.
-- The RTX client module (gmsv_nlrtxclient) runs this once in the menu realm of an RTX start, so it never runs without
-- RTX; the computer's facts come from its menu API (system), which an older module lacks: then only the loader's
-- start-up report's memory and NVIDIA card are compared. GMod's menu files are never changed on disk: its functions and
-- its window's control table are wrapped in memory. Edit the English text below; its translations are in
-- companion/i18n/<language>.po. Documented in requirements.lua.md.
if not MENU_DLL or NativeLoaderRequirements then return end

local api = rawget(_G, "__NATIVELOADER_MENU_API")
local read = istable(api) and isfunction(api.read) and api.read or nil
local systemFacts = istable(api) and isfunction(api.system) and api.system or nil
local function N(text) return text end

local TEXT = {
    belowTitle = N"This computer is below the minimum specification for RTX Remix",
    unsupported = N"Your hardware is not supported, and RTX Remix is expected to break on this computer: crashes, missing images or very low frame rates.",
    dismiss = N"Dismiss",
    warnAgain = N"Show the warning again",
    dismissedNote = N"You dismissed this warning: the main menu's warning sign no longer counts it.",
    windows = N"Operating system",
    processor = N"Processor",
    memory = N"Memory",
    graphics = N"Graphics card",
    windowsHave = N"%s, build %s",
    processorHave = N"%s, %s cores",
    memoryInstalled = N"%s installed",
    memoryUsable = N"%s usable",
    graphicsHave = N"%s with %s of video memory",
    unknown = N"unknown",
    windowsMin = N"Windows 11, 64-bit",
    either = N"%s or %s",
    graphicsMin = N"%s, with at least %s of video memory",
    gigabytes = N"%s GB",
    megabytes = N"%s MB",
    specTitle = N"Minimum specification",
    specIntro = N"RTX Remix needs at least this hardware. On a computer below it, RTX Remix is not supported and is expected to break.",
    specMeets = N"This computer meets the minimum specification.",
    specUnknown = N"Some of this computer could not be checked; the rest meets the minimum specification.",
    meets = N"Meets the minimum",
    below = N"Below the minimum",
    unchecked = N"Could not be checked",
    thisComputer = N"This computer: %s",
    minimum = N"Minimum: %s",
    hiddenTitle = N"GMod's warnings while RTX Remix is on",
    hiddenWhy = N"The Problems tab leaves out GMod's warnings about pixel and vertex shaders, HDR lighting, the DirectX level, specular reflections, bump mapping and multicore rendering. RTX Remix sets these on purpose: it draws the game with path tracing instead of GMod's shaders. They do not matter, and their quick fixes would undo RTX Remix's settings.",
    hiddenNow = N"Left out in this start:",
    hiddenNone = N"None in this start.",
    -- GMod's own words for the option and its values (Options > Video > Advanced...: GameUI_Texture_Detail and its
    -- values), so a player finds them in the game's dialog in every language.
    textureTitle = N"Texture detail",
    textureMedium = N"Texture detail is set to Medium",
    textureLow = N"Texture detail is set to Low",
    textureWhy = N"Below High, the game loads its textures at a smaller size, so RTX materials and the PBR of maps no longer match them.",
    textureHow = N"Set Options > Video > Advanced... > Texture detail to High or Very High, then load the map again.",
    textureRaised = N"RTX Remix set Texture detail to High for this session; your saved setting is unchanged.",
}

-- Product names stay as they are in every language.
local TAB = "RTX Remix"
local MIN_PROCESSORS = { "Intel Core i5-10600K", "AMD Ryzen 5 5600X" }
local MIN_GRAPHICS = { "NVIDIA GeForce RTX 3060 8 GB Laptop GPU", "AMD Radeon RX 6700 XT 12 GB" }
local MIN_WINDOWS_BUILD = 22000                 -- Windows 11's first build
local MIN_CORES = 6                             -- the i5-10600K's and the Ryzen 5 5600X's physical cores
local MIN_AMD_FAMILY = 25                       -- CPUID family 0x19: Zen 3, the Ryzen 5 5600X's generation
local MIN_INTEL_GENERATION = 10                 -- the i5-10600K's
local MIN_MEMORY_GB = 16
local MIN_VIDEO_GB = 8
local GIB, MIB = 1073741824, 1048576
-- Windows reports less than a size's nominal amount: an 8 GB card's dedicated memory reads about 7.8 GiB (a 32 GB card
-- read 32,187 MiB on the PoC), and 16 GB installed leaves a little less, or 2 GB less with integrated graphics, usable.
local VIDEO_FLOOR = 7 * GIB                     -- above any 6 GB card, below any 8 GB card
local INSTALLED_FLOOR = 15 * GIB                -- the firmware's total, exact for whole modules
local USABLE_FLOOR = 13.5 * GIB                 -- only when the installed total is unknown
local NVIDIA, AMD, INTEL = 0x10DE, 0x1002, 0x8086

local COOKIE = "nativeloader.requirements-notice"
local TEXTURE_COOKIE = "nativeloader.texture-detail-notice"

local ALIASES = { zh = "zh-CN", ["zh-cn"] = "zh-CN", ["zh-tw"] = "zh-TW" }
local catalog
-- As the multiplayer notice: the companion's language is a client convar the menu realm cannot see, so the companion
-- keeps a copy in data/nativeloader_companion/language.txt (nativeloader/i18n.lua).
local function languageCode()
    local chosen = GetConVar("nativeloader_language")
    local code = chosen and chosen:GetString() or ""
    if code == "" then
        local saved = file and isfunction(file.Read)
            and not (isfunction(file.Size) and file.Size("nativeloader_companion/language.txt", "DATA") == 0)  -- GMod's menu raises an error for an empty file
            and file.Read("nativeloader_companion/language.txt", "DATA")
        if isstring(saved) and #saved <= 16 and saved:match("^[%w%-]+$") then code = saved end
    end
    if code == "" then
        local gmod = GetConVar("gmod_language")
        code = gmod and gmod:GetString() or "en"
    end
    return ALIASES[string.lower(code)] or code
end
-- The menu realm has no CompileString (PoC, R24), only RunString: the table goes through a global taken at once.
local function loadCatalog(source)
    if isfunction(CompileString) then
        local chunk = CompileString(source, "nativeloader/i18n_data.lua", false)
        local ok, data = false, nil
        if isfunction(chunk) then ok, data = pcall(chunk) end
        return ok and istable(data) and data or nil
    end
    if not isfunction(RunString) then return nil end
    local key = "__NATIVELOADER_I18N_DATA"
    rawset(_G, key, nil)
    pcall(RunString, key .. " = (function()\n" .. source .. "\nend)()", "nativeloader/i18n_data.lua", false)
    local data = rawget(_G, key)
    rawset(_G, key, nil)
    return istable(data) and data or nil
end
local function L(text)
    local code = languageCode()
    if code == "en" or code == "" then return text end
    if catalog == nil then
        catalog = false
        local source = read and read("nativeloader/nativeloader/i18n_data.lua")
        if isstring(source) then catalog = loadCatalog(source) or false end
    end
    local phrases = catalog and catalog[code]
    local translated = istable(phrases) and phrases[text]
    return isstring(translated) and translated ~= "" and translated or text
end

-- A size as people name memory: whole GB (rounded up from a little under, as Windows reads cards and modules), MB
-- below 1 GB, or tenths of a GB; its spaces no-break spaces, so a line never ends between number and unit.
local NBSP = "\194\160"
local function size(bytes, tenths)
    bytes = math.max(0, tonumber(bytes) or 0)
    local text
    if bytes < GIB then
        text = string.format(L(TEXT.megabytes), string.format("%d", math.floor(bytes / MIB + 0.5)))
    elseif tenths then
        text = string.format(L(TEXT.gigabytes), string.format("%.1f", bytes / GIB))
    else
        text = string.format(L(TEXT.gigabytes), string.format("%d", math.ceil(bytes / GIB - 0.05)))
    end
    return (string.gsub(text, " ", NBSP))
end

-- The loader's start-up report, or nil.
local function report()
    local ok, text = pcall(file.Read, "native-loader/status.json", "DATA")
    if not ok or not isstring(text) or #text > 8 * 1024 * 1024 then return nil end
    local status = util.JSONToTable(text)
    return istable(status) and status or nil
end

-- This computer: from the RTX client module, or what the loader's report has (its usable memory and the largest
-- NVIDIA card) for a module without system(). Returns the facts and, without the module's, why.
local function readFacts()
    if systemFacts then
        local ok, facts, why = pcall(systemFacts)
        if ok and istable(facts) then facts.source = "module" return facts end
        if not ok then why = facts end
        MsgN("[nativeloader] requirements: the RTX client module did not read this computer (" .. tostring(why) .. ")")
    end
    local facts = { source = "report" }
    local status = report()
    local activation = istable(status) and status.activation or nil
    local memory = istable(activation) and activation.memory or nil
    local tier = istable(activation) and activation.performance_tier or nil
    if istable(memory) and (tonumber(memory.ram_mib) or 0) > 0 then
        facts.memory = { installed = 0, usable = tonumber(memory.ram_mib) * MIB }
    end
    if istable(tier) and isstring(tier.adapter) and tier.adapter ~= "" then
        facts.graphics = { { name = tier.adapter, vendor = NVIDIA, dedicated = (tonumber(tier.dedicated_vram_mib) or 0) * MIB } }
    end
    return facts, systemFacts and "the RTX client module did not answer" or "this RTX client module does not read the computer"
end

-- Each check: { key, verdict = "ok" | "below" | "unknown", have = what this computer has (text), minimum = (text) }.
local function windowsCheck(windows)
    local check = { key = "windows", minimum = L(TEXT.windowsMin) }
    local build = istable(windows) and tonumber(windows.build) or 0
    local major = istable(windows) and tonumber(windows.major) or 0
    if build <= 0 or major <= 0 then
        check.verdict, check.have = "unknown", L(TEXT.unknown)
        return check
    end
    local eleven = major > 10 or (major == 10 and build >= MIN_WINDOWS_BUILD)
    local name = eleven and "Windows 11" or (major == 10 and "Windows 10" or string.format("Windows %d.%d", major, tonumber(windows.minor) or 0))
    check.have = string.format(L(TEXT.windowsHave), name, string.format("%d", build))
    check.verdict = eleven and "ok" or "below"
    return check
end

-- The Intel Core generation the brand string names: 10 to 19 for "i5-10600K" up to the 14th, 1 to 9 for older
-- four-digit and three-digit numbers, 20 for the Core Ultra and Core 3/5/7 names that followed (2023 on); nil otherwise
-- (Xeon, Pentium, Celeron, Atom and N-series names).
local function intelGeneration(name)
    local upper = string.upper(name or "")
    if upper:find("CORE%(TM%) ULTRA") or upper:find("CORE ULTRA", 1, true) then return 20 end
    local digits = upper:match("CORE%(TM%) I[3579]%-(%d%d%d%d?%d?)") or upper:match("CORE I[3579]%-(%d%d%d%d?%d?)")
    if digits then
        if #digits >= 5 then return tonumber(digits:sub(1, 2)) end
        if #digits == 4 then return tonumber(digits:sub(1, 1)) end
        return 1
    end
    if upper:match("CORE%(TM%) [357] %d%d%d") or upper:match("CORE [357] %d%d%d") then return 20 end
    return nil
end

local function processorCheck(processor)
    local check = { key = "processor", minimum = string.format(L(TEXT.either), MIN_PROCESSORS[1], MIN_PROCESSORS[2]) }
    if not istable(processor) then
        check.verdict, check.have = "unknown", L(TEXT.unknown)
        return check
    end
    local name = isstring(processor.name) and processor.name ~= "" and processor.name or L(TEXT.unknown)
    local cores = math.floor(tonumber(processor.cores) or 0)
    check.have = cores > 0 and string.format(L(TEXT.processorHave), name, string.format("%d", cores)) or name
    local vendor = isstring(processor.vendor) and processor.vendor or ""
    local upper = string.upper(name)
    local generation -- true, false or nil (unknown)
    if vendor == "AuthenticAMD" or (vendor == "" and upper:find("AMD", 1, true)) then
        local family = tonumber(processor.family) or 0
        if family > 0 then generation = family >= MIN_AMD_FAMILY end
    elseif vendor == "GenuineIntel" or (vendor == "" and upper:find("INTEL", 1, true)) then
        local intel = intelGeneration(name)
        if intel then generation = intel >= MIN_INTEL_GENERATION end
    end
    if generation == false or (cores > 0 and cores < MIN_CORES) then
        check.verdict = "below"
    elseif generation == true and cores >= MIN_CORES then
        check.verdict = "ok"
    else
        check.verdict = "unknown"
    end
    return check
end

local function memoryCheck(memory)
    local check = { key = "memory", minimum = size(MIN_MEMORY_GB * GIB) }
    local installed = istable(memory) and tonumber(memory.installed) or 0
    local usable = istable(memory) and tonumber(memory.usable) or 0
    if installed > 0 then
        check.have = string.format(L(TEXT.memoryInstalled), size(installed))
        check.verdict = installed >= INSTALLED_FLOOR and "ok" or "below"
    elseif usable > 0 then
        check.have = string.format(L(TEXT.memoryUsable), size(usable, true))
        check.verdict = usable >= USABLE_FLOOR and "ok" or "below"
    else
        check.verdict, check.have = "unknown", L(TEXT.unknown)
    end
    return check
end

-- The model rule for one adapter: "ok" (ray tracing hardware of the minimum's class or newer), "below" or "unknown".
-- NVIDIA: GeForce RTX 3060 and up in the 30 series, any RTX of the 40 series and later; professional RTX cards
-- (RTX A2000, RTX 2000 Ada, RTX PRO) by their memory; Quadro RTX and TITAN RTX (the 20 series' generation), the RTX 20
-- series and cards without RTX are below. AMD: Radeon RX 6700 and up in the 6000 series, RX 7600 and up in the 7000
-- series, RX 9060 and up in the 9000 series (which names its class in the third digit), Radeon PRO W cards alike;
-- older Radeon cards (no ray tracing) and integrated Radeon graphics are below. Intel and any other graphics are not in
-- the minimum specification: below.
local function graphicsModel(name, vendor)
    local upper = string.upper(name or "")
    if vendor == NVIDIA or upper:find("NVIDIA", 1, true) then
        local digits = upper:match("RTX%s*(%d%d%d%d)%f[^%d]")
        if digits and digits:sub(4, 4) == "0" and tonumber(digits:sub(3, 3)) >= 5 then
            local series, class = tonumber(digits:sub(1, 2)), tonumber(digits:sub(3, 3))
            if series >= 40 then return "ok" end
            if series == 30 then return class >= 6 and "ok" or "below" end
            return "below"
        end
        if upper:find("QUADRO", 1, true) or upper:find("TITAN", 1, true) then return "below" end
        if upper:find("RTX", 1, true) then return "ok" end
        return "below"
    end
    if vendor == AMD or upper:find("RADEON", 1, true) then
        local digits = upper:match("RX%s*(%d%d%d%d)%f[^%d]") or upper:match("PRO%s*W(%d%d%d%d)%f[^%d]")
        if digits then
            local series = tonumber(digits:sub(1, 1))
            if series <= 5 then return "below" end
            if series == 6 then return tonumber(digits:sub(2, 2)) >= 7 and "ok" or "below" end
            if series == 7 then return tonumber(digits:sub(2, 2)) >= 6 and "ok" or "below" end
            return tonumber(digits:sub(3, 3)) >= 6 and "ok" or "below"
        end
        if upper:match("RX%s*%d%d%d%d%d") then return "unknown" end -- a numbering that came after this was written
        return "below"
    end
    return "below"
end

local function graphicsCheck(graphics)
    local check = { key = "graphics", minimum = string.format(L(TEXT.graphicsMin),
        string.format(L(TEXT.either), MIN_GRAPHICS[1], MIN_GRAPHICS[2]), size(MIN_VIDEO_GB * GIB)) }
    if not istable(graphics) or #graphics == 0 then
        check.verdict, check.have = "unknown", L(TEXT.unknown)
        return check
    end
    -- The card RTX Remix can use: the first that meets the minimum, else one that could not be checked, else the one
    -- with the most video memory.
    local best, bestRank, bestMemory = nil, -1, -1
    for _, adapter in ipairs(graphics) do
        if istable(adapter) then
            local memory = math.max(0, tonumber(adapter.dedicated) or 0)
            local model = graphicsModel(adapter.name, tonumber(adapter.vendor) or 0)
            local verdict = (model == "below" or memory < VIDEO_FLOOR) and "below" or model
            local rank = verdict == "ok" and 2 or verdict == "unknown" and 1 or 0
            if rank > bestRank or (rank == bestRank and memory > bestMemory) then
                best, bestRank, bestMemory = { adapter = adapter, verdict = verdict, memory = memory }, rank, memory
            end
        end
    end
    if not best then
        check.verdict, check.have = "unknown", L(TEXT.unknown)
        return check
    end
    local name = isstring(best.adapter.name) and best.adapter.name ~= "" and best.adapter.name or L(TEXT.unknown)
    check.have = string.format(L(TEXT.graphicsHave), name, size(best.memory))
    check.verdict = best.verdict
    return check
end

-- The four checks in the order they are shown, and "ok", "below" (any check below) or "unknown".
local function evaluate(facts)
    facts = istable(facts) and facts or {}
    local checks = { windowsCheck(facts.windows), processorCheck(facts.processor), memoryCheck(facts.memory),
                     graphicsCheck(facts.graphics) }
    local verdict = "ok"
    for _, check in ipairs(checks) do
        if check.verdict == "below" then verdict = "below" break end
        if check.verdict == "unknown" then verdict = "unknown" end
    end
    return checks, verdict
end

-- Which checks fall short, as the Dismiss choice keeps it: a computer that falls short in another way later (or in
-- fewer ways) is warned again.
local function signature(checks)
    local keys = {}
    for _, check in ipairs(checks) do if check.verdict == "below" then keys[#keys + 1] = check.key end end
    return table.concat(keys, ",")
end

local LABELS = { windows = TEXT.windows, processor = TEXT.processor, memory = TEXT.memory, graphics = TEXT.graphics }
local facts, factsProblem = readFacts()
local checks, verdict = evaluate(facts)
local sample = nil -- { checks, verdict, dismissed, sample = true } while a preview shows it instead of this computer

local function dismissed()
    local value = cookie.GetString(COOKIE, "")
    return verdict == "below" and value == "dismissed:" .. signature(checks)
end

-- GMod's Texture detail (Options > Video > Advanced...) is mat_picmip: -1 Very High, 0 High, 1 Medium, 2 Low (the
-- dialog shows Low for anything higher). Above 0 the game skips that many top mips of every texture without the VTF
-- flag NOLOD, and Remix hashes the top mip it gets. Read as the engine reads it (a whole number, cut towards zero); a
-- convar the menu cannot read counts as High.
local function textureLevel()
    if not isfunction(GetConVarNumber) then return 0 end
    local ok, value = pcall(GetConVarNumber, "mat_picmip")
    value = ok and tonumber(value) or nil
    if not value or value ~= value then return 0 end
    value = math.max(-16, math.min(value, 16))
    return value >= 0 and math.floor(value) or math.ceil(value)
end
local TEXTURE_LEVELS = { [1] = "medium", [2] = "low" }
local function textureName(level) return TEXTURE_LEVELS[math.min(level, 2)] end

-- An RTX start raises Texture detail to High for this session when it is below High (the user's answer of 2026-12-18,
-- "Only when below High"). The menu realm may set mat_picmip (menusystem.dll's list of commands it refuses leaves it
-- out; client Lua's list in client.dll has it), and the game saves Texture detail only when mat_savechanges runs, as
-- its video options do when the player applies them: a command changes this session alone and the player's saved
-- setting stays as it was. Asked once, at the menu's start; the engine runs the command on its next frame, and a raise
-- not seen within RAISE_WAIT seconds counts as failed, so the warning shows. A change after it is the player's: it is
-- never raised again in this session, and a level below High the player chose then is kept for later starts
-- (KEPT_COOKIE) until it no longer matches what the game starts with or the reset command clears it.
local RAISE_WAIT = 3
local KEPT_COOKIE = "nativeloader.texture-detail-kept"
local raise -- nil, or { from, name, asked, kept, applied, failed, changed }
local function clock() return isfunction(SysTime) and SysTime() or os.clock() end
local function raiseTextureDetail()
    local level = textureLevel()
    if level <= 0 then return end
    raise = { from = level, name = textureName(level) }
    if cookie.GetString(KEPT_COOKIE, "") == tostring(level) then
        raise.kept = true
        return
    end
    raise.asked = clock()
    if not (isfunction(RunConsoleCommand) and pcall(RunConsoleCommand, "mat_picmip", "0")) then raise.failed = true end
end
-- The raise's state for a level read now: applied once the game is at High or above; failed when it stays below past
-- RAISE_WAIT; changed (by the player) when it leaves High afterwards. From then on the kept level follows the player's
-- latest choice in this session: a level below High, or nothing once they are back at High or above.
local function noteRaise(level)
    if not raise or raise.kept or raise.failed then return end
    if not raise.applied then
        if level <= 0 then
            raise.applied = true
        elseif clock() - raise.asked >= RAISE_WAIT then
            raise.failed = true
        end
        return
    end
    if level ~= 0 then raise.changed = true end
    if raise.changed then
        local keep = level > 0 and tostring(level) or ""
        if cookie.GetString(KEPT_COOKIE, "") ~= keep then cookie.Set(KEPT_COOKIE, keep) end
    end
end
local function raiseStatus()
    if not raise then return "none" end
    if raise.kept then return "kept" end
    if raise.failed then return "failed" end
    if raise.changed then return "changed" end
    return raise.applied and "applied" or "pending"
end

-- The Texture detail now: "ok" at High or above, or while this start's raise is under way or held; "below" otherwise,
-- warned about unless dismissed for the name shown (medium or low), so a player who goes lower later is warned again.
-- `raised` names the level the player's saved setting has while this start holds it at High.
local function textureState()
    local level = textureLevel()
    noteRaise(level)
    local status = raiseStatus()
    local state = { level = level, verdict = level > 0 and "below" or "ok", dismissed = false, raise = status }
    if status == "pending" or (status == "applied" and level <= 0) then
        state.verdict, state.raised = "ok", raise.name
    end
    if state.verdict == "below" then
        state.name = textureName(level)
        state.dismissed = cookie.GetString(TEXTURE_COOKIE, "") == "dismissed:" .. state.name
    end
    return state
end

-- GMod's own warnings that an RTX start causes on purpose (problems.lua): the hardware checks run once at the menu's
-- start from the Direct3D 9 capabilities the Remix runtime reports, and their ids are their texts; the configuration
-- checks run every second, on the DirectX level those capabilities give (80) and on the RTX package's session settings
-- (cfg/nativeloader_session.cfg: mat_specular 0, mat_bumpmap 0, gmod_mcore_test 1). Others stay as GMod shows them.
local HIDDEN = { "#problem.no_ps14", "#problem.no_hdr", "#problem.no_vs20", "#problem.no_ps20", "mat_dxlevel",
                 "mat_specular", "mat_bumpmap", "gmod_mcore_test" }
local HIDE = {}
for _, id in ipairs(HIDDEN) do HIDE[id] = true end
local hidden = {}           -- id -> the problem GMod raised, as it raised it, while it holds
local fireWrapper, clearWrapper

local function wrapProblems()
    local fire = rawget(_G, "FireProblem")
    if isfunction(fire) and fire ~= fireWrapper then
        local original = fire
        fireWrapper = function(problem, ...)
            local id = istable(problem) and (problem.id or problem.text) or nil
            if id ~= nil and HIDE[id] then
                hidden[id] = problem
                return
            end
            return original(problem, ...)
        end
        FireProblem = fireWrapper
    end
    local clear = rawget(_G, "ClearProblem")
    if isfunction(clear) and clear ~= clearWrapper then
        local original = clear
        clearWrapper = function(id, ...)
            if id ~= nil and HIDE[id] then hidden[id] = nil end
            return original(id, ...)
        end
        ClearProblem = clearWrapper
    end
    -- What GMod raised before this script ran (the hardware checks, a second of configuration checks).
    local problems = rawget(_G, "Problems")
    if istable(problems) and isfunction(clearWrapper) then
        for _, id in ipairs(HIDDEN) do
            local problem = problems[id]
            if problem ~= nil then
                clearWrapper(id)
                hidden[id] = problem
            end
        end
    end
end

local function hiddenTexts()
    local out = {}
    for _, id in ipairs(HIDDEN) do
        local problem = hidden[id]
        if problem ~= nil then
            local text = istable(problem) and isstring(problem.text) and problem.text or id
            if language and isfunction(language.GetPhrase) then text = language.GetPhrase(text) end
            out[#out + 1] = text
        end
    end
    return out
end

local function scale() return math.max(0.65, ScrH() / 1080) end
local function px(n) return math.floor(n * scale() + 0.5) end
-- Tahoma with `extended`, as the multiplayer notice: Windows then supplies the other languages' glyphs. Made again
-- only when the screen's height changed.
local fontScale
local function fonts()
    if fontScale == scale() then return end
    fontScale = scale()
    local function font(name, height, weight)
        surface.CreateFont(name, { font = "Tahoma", size = px(height), weight = weight, antialias = true, extended = true })
    end
    font("NativeLoaderSpecTitle", 27, 800)
    font("NativeLoaderSpecHeading", 22, 800)
    font("NativeLoaderSpecText", 19, 500)
    font("NativeLoaderSpecButton", 19, 800)
end

-- Lines broken at spaces, and between any two characters of a script written without them (CJK).
local function wrap(text, font, wide)
    surface.SetFont(font)
    local tokens, word = {}, ""
    for _, code in utf8.codes(text) do
        local char = utf8.char(code)
        if code == 32 then
            tokens[#tokens + 1] = word .. " "
            word = ""
        elseif code >= 0x2E80 then
            if word ~= "" then tokens[#tokens + 1] = word end
            tokens[#tokens + 1] = char
            word = ""
        else
            word = word .. char
        end
    end
    if word ~= "" then tokens[#tokens + 1] = word end
    local lines, line = {}, ""
    for _, token in ipairs(tokens) do
        local candidate = line .. token
        if line ~= "" and surface.GetTextSize(string.TrimRight(candidate)) > wide then
            lines[#lines + 1] = string.TrimRight(line)
            line = string.TrimLeft(token)
        else
            line = candidate
        end
    end
    if line ~= "" then lines[#lines + 1] = string.TrimRight(line) end
    return lines
end

local COLORS = {
    text = Color(255, 246, 232), dim = Color(205, 200, 190), heading = Color(255, 255, 255),
    ok = Color(120, 210, 120), below = Color(255, 120, 90), unknown = Color(225, 200, 110),
    group = Color(50, 50, 50), block = Color(75, 75, 75), warning = Color(96, 40, 32),
}
local VERDICT_TEXT = { ok = TEXT.meets, below = TEXT.below, unknown = TEXT.unchecked }

-- What the tab and the warning sign show: the sample while a preview shows it, else this computer; and the Texture
-- detail as it is now (a preview leaves it alone).
local function current()
    local state = sample or { checks = checks, verdict = verdict, dismissed = dismissed(), sample = false }
    return { checks = state.checks, verdict = state.verdict, dismissed = state.dismissed, sample = state.sample,
             texture = textureState() }
end
-- The minimum specification's warning is on: below the minimum, not dismissed.
local function warningOn()
    local state = current()
    return state.verdict == "below" and not state.dismissed
end
local function textureWarningOn(texture)
    texture = texture or textureState()
    return texture.verdict == "below" and not texture.dismissed
end
-- How many of the tab's warnings are on: each counts one on the main menu's warning sign.
local function warnings()
    return (warningOn() and 1 or 0) + (textureWarningOn() and 1 or 0)
end

-- The main menu's warning sign (garrysmod/html/menu.html, fed by mainmenu.lua's SetProblemCount): GMod's count of its
-- Lua errors and problems, plus each of this tab's warnings while it is on, at GMod's yellow (severity 1). GMod sends
-- its count from problems.lua's locals; the wrapper adds ours. refreshBadge sends GMod's count again, made as its
-- RecountProblems makes it from the globals ErrorLog and Problems, so a change of a warning shows at once.
local SEVERITY = 1
local badgeWrapper, badgeMenu
local function wrapBadge()
    local menu = rawget(_G, "pnlMainMenu")
    if not IsValid(menu) or not isfunction(menu.SetProblemCount) then return nil end
    if menu == badgeMenu and menu.SetProblemCount == badgeWrapper then return menu end
    local original = menu.SetProblemCount
    badgeWrapper = function(self, count, severity, ...)
        local ours = warnings()
        if ours > 0 then
            count = (tonumber(count) or 0) + ours
            severity = math.max(tonumber(severity) or 0, SEVERITY)
        end
        return original(self, count, severity, ...)
    end
    menu.SetProblemCount = badgeWrapper
    badgeMenu = menu
    return menu
end
local function refreshBadge()
    local menu = wrapBadge()
    if not menu then return end
    local count, severity = 0, 0
    for _, list in ipairs({ rawget(_G, "ErrorLog"), rawget(_G, "Problems") }) do
        if istable(list) then
            for _, item in pairs(list) do
                count = count + 1
                severity = math.max(severity, istable(item) and tonumber(item.severity) or 0)
            end
        end
    end
    menu:SetProblemCount(count, severity)
end

-- The RTX Remix tab's content for a width: draw operations, the height they take, and where each warning's button goes
-- (places.texture and places.spec, each { x, y }), as GMod's own problem groups look (dark rounded boxes, a coloured
-- bar for each check).
local function layout(wide, shown, places)
    local ops, pad, y = {}, px(10), 0
    local inner = wide - pad * 2
    local function paragraph(text, font, color, x, width)
        local lines = wrap(text, font, width)
        surface.SetFont(font)
        local _, tall = surface.GetTextSize("Ag")
        for i, value in ipairs(lines) do ops[#ops + 1] = { "text", value, font, x, y + (i - 1) * tall, color } end
        y = y + tall * #lines
    end
    local function group(title, fill)
        local top = y
        ops[#ops + 1] = { "box", 0, top, wide, 0, COLORS.group }
        local box = ops[#ops]
        y = y + px(8)
        paragraph(title, "NativeLoaderSpecTitle", COLORS.heading, pad, inner)
        y = y + px(6)
        fill()
        y = y + px(10)
        box[5] = y - top
        y = y + px(10)
    end
    -- Texture detail, first: the line that this start raised it for the session; or, below High, the one warning a
    -- player fixes in a minute (dismissed, its line, a note and the button that brings it back).
    local texture = shown.texture
    if texture and texture.raised then
        group(L(TEXT.textureTitle), function()
            local top = y
            ops[#ops + 1] = { "box", pad, top, inner, 0, COLORS.block }
            local box = ops[#ops]
            y = y + px(10)
            paragraph(L(TEXT.textureRaised), "NativeLoaderSpecText", COLORS.ok, pad + px(12), inner - px(24))
            y = y + px(10)
            box[5] = y - top
        end)
    elseif texture and texture.verdict == "below" then
        group(L(TEXT.textureTitle), function()
            local top = y
            ops[#ops + 1] = { "box", pad, top, inner, 0, texture.dismissed and COLORS.block or COLORS.warning }
            local box = ops[#ops]
            y = y + px(10)
            local x, width = pad + px(12), inner - px(24)
            paragraph(L(texture.name == "low" and TEXT.textureLow or TEXT.textureMedium), "NativeLoaderSpecHeading",
                texture.dismissed and COLORS.dim or COLORS.heading, x, width)
            y = y + px(4)
            if texture.dismissed then
                paragraph(L(TEXT.dismissedNote), "NativeLoaderSpecText", COLORS.dim, x, width)
            else
                paragraph(L(TEXT.textureWhy), "NativeLoaderSpecText", COLORS.text, x, width)
                y = y + px(4)
                paragraph(L(TEXT.textureHow), "NativeLoaderSpecText", COLORS.text, x, width)
            end
            y = y + px(10)
            if places then places.texture = { x = x, y = y } end
            y = y + px(40) + px(12)
            box[5] = y - top
        end)
    end
    group(L(TEXT.specTitle), function()
        paragraph(L(TEXT.specIntro), "NativeLoaderSpecText", COLORS.dim, pad, inner)
        y = y + px(8)
        for _, check in ipairs(shown.checks) do
            local top = y
            ops[#ops + 1] = { "box", pad, top, inner, 0, COLORS.block }
            local box = ops[#ops]
            ops[#ops + 1] = { "bar", pad, top, px(8), 0, COLORS[check.verdict] }
            local bar = ops[#ops]
            y = y + px(8)
            local x, width = pad + px(20), inner - px(30)
            paragraph(L(LABELS[check.key]) .. " - " .. L(VERDICT_TEXT[check.verdict]), "NativeLoaderSpecHeading", COLORS[check.verdict], x, width)
            paragraph(string.format(L(TEXT.thisComputer), check.have), "NativeLoaderSpecText", COLORS.text, x, width)
            paragraph(string.format(L(TEXT.minimum), check.minimum), "NativeLoaderSpecText", COLORS.dim, x, width)
            y = y + px(8)
            box[5], bar[5] = y - top, y - top
            y = y + px(4)
        end
        y = y + px(6)
        if shown.verdict == "below" then
            -- The warning, with its Dismiss button; once dismissed, a note and the button that brings it back.
            local top = y
            ops[#ops + 1] = { "box", pad, top, inner, 0, shown.dismissed and COLORS.block or COLORS.warning }
            local box = ops[#ops]
            y = y + px(10)
            local x, width = pad + px(12), inner - px(24)
            if shown.dismissed then
                paragraph(L(TEXT.dismissedNote), "NativeLoaderSpecText", COLORS.dim, x, width)
            else
                paragraph(L(TEXT.belowTitle), "NativeLoaderSpecHeading", COLORS.heading, x, width)
                y = y + px(4)
                paragraph(L(TEXT.unsupported), "NativeLoaderSpecText", COLORS.text, x, width)
            end
            y = y + px(10)
            if places then places.spec = { x = x, y = y } end
            y = y + px(40) + px(12)
            box[5] = y - top
        else
            paragraph(L(shown.verdict == "ok" and TEXT.specMeets or TEXT.specUnknown), "NativeLoaderSpecHeading",
                shown.verdict == "ok" and COLORS.ok or COLORS.unknown, pad, inner)
        end
    end)
    group(L(TEXT.hiddenTitle), function()
        paragraph(L(TEXT.hiddenWhy), "NativeLoaderSpecText", COLORS.dim, pad, inner)
        y = y + px(8)
        local texts = shown.hidden
        paragraph(L(#texts > 0 and TEXT.hiddenNow or TEXT.hiddenNone), "NativeLoaderSpecHeading", COLORS.text, pad, inner)
        for _, text in ipairs(texts) do
            y = y + px(4)
            paragraph("- " .. text, "NativeLoaderSpecText", COLORS.text, pad + px(12), inner - px(12))
        end
    end)
    return ops, y
end

local function paint(ops)
    for _, op in ipairs(ops) do
        if op[1] == "text" then
            draw.SimpleText(op[2], op[3], op[4], op[5], op[6])
        elseif op[1] == "box" then
            draw.RoundedBox(px(4), op[2], op[3], op[4], op[5], op[6])
        elseif op[1] == "bar" then
            draw.RoundedBox(0, op[2], op[3], op[4], op[5], op[6])
        end
    end
end

local function tabIcon(state)
    local spec = state.verdict == "below" and not state.dismissed
    local texture = state.texture ~= nil and textureWarningOn(state.texture)
    return (spec or texture) and "icon16/error.png" or "icon16/monitor.png"
end

-- A warning's button at its place in the tab (hidden without one): Dismiss, or Show the warning again once dismissed.
local function placeButton(button, place, dismissedNow)
    if not place then
        button:SetVisible(false)
        return
    end
    local label = L(dismissedNow and TEXT.warnAgain or TEXT.dismiss)
    local colors = dismissedNow and { Color(48, 52, 60), Color(70, 76, 88), Color(120, 128, 140) }
        or { Color(112, 48, 38), Color(150, 68, 52), Color(222, 150, 130) }
    surface.SetFont("NativeLoaderSpecButton")
    button:SetText(label)
    button:SetPos(place.x, place.y)
    button:SetSize(select(1, surface.GetTextSize(label)) + px(48), px(40))
    button.Paint = function(panel, bw, bh)
        draw.RoundedBox(px(5), 0, 0, bw, bh, colors[3])
        draw.RoundedBox(px(4), px(2), px(2), bw - px(4), bh - px(4), panel:IsHovered() and colors[2] or colors[1])
    end
    button:SetVisible(true)
end

-- The last window's: the window, its tab, its minimum specification warning's button, its sample (or nil), its view.
local lastWindow, lastTab, lastButton, lastOwn, lastView
local function addTab(window)
    local sheet = window and window.Tabs
    if not IsValid(sheet) or not isfunction(sheet.AddSheet) then return end
    fonts()
    -- A window opened during a preview keeps showing its sample; any other shows this computer as it is now. The
    -- Texture detail is the game's as it is now in every window.
    local own = sample
    local function state()
        local shown = own or current()
        return { checks = shown.checks, verdict = shown.verdict, dismissed = shown.dismissed, sample = own ~= nil,
                 hidden = hiddenTexts(), texture = textureState() }
    end
    local scroll = vgui.Create("DScrollPanel", sheet)
    local view = vgui.Create("DPanel", scroll)
    view:Dock(TOP)
    view.ops = {}
    view.Paint = function(self) paint(self.ops) end
    local function newButton()
        local made = vgui.Create("DButton", view)
        made:SetFont("NativeLoaderSpecButton")
        made:SetTextColor(Color(255, 255, 255))
        made:SetVisible(false)
        return made
    end
    local button, textureButton = newButton(), newButton()
    local entry
    -- After a warning changed (a button, or the setting in the game's video options): the count, the content, the icon.
    view.Refresh = function()
        refreshBadge()
        view.wide = nil
        view:InvalidateLayout()
        local tab = istable(entry) and entry.Tab or nil
        if IsValid(tab) and IsValid(tab.Image) then tab.Image:SetImage(tabIcon(state())) end
    end
    button.DoClick = function()
        local shown = state()
        if own then
            own.dismissed = not own.dismissed
        else
            cookie.Set(COOKIE, shown.dismissed and "" or "dismissed:" .. signature(checks))
        end
        view.Refresh()
    end
    textureButton.DoClick = function()
        local texture = textureState()
        if texture.verdict ~= "below" then return end
        cookie.Set(TEXTURE_COOKIE, texture.dismissed and "" or "dismissed:" .. texture.name)
        view.Refresh()
    end
    view.PerformLayout = function(self, w)
        if w <= 0 or self.wide == w then return end
        self.wide = w
        local shown = state()
        local places = {}
        local ops, tall = layout(w, shown, places)
        self.ops = ops
        placeButton(button, places.spec, shown.dismissed)
        placeButton(textureButton, places.texture, shown.texture.dismissed)
        self:SetTall(tall)
        -- The scroll panel's canvas takes its height from its children: lay it out again.
        if isfunction(self.InvalidateParent) then self:InvalidateParent() end
    end
    entry = sheet:AddSheet(TAB, scroll, tabIcon(state()))
    lastWindow, lastTab = window, istable(entry) and entry.Tab or nil
    lastButton, lastOwn, lastView = button, own, view
end

local initWrapper, openWrapper
local function wrapWindow()
    local control = vgui and isfunction(vgui.GetControlTable) and vgui.GetControlTable("ProblemsPanel") or nil
    if not istable(control) or not isfunction(control.Init) or control.Init == initWrapper then return end
    local original = control.Init
    initWrapper = function(self, ...)
        original(self, ...)
        local ok, problem = pcall(addTab, self)
        if not ok then MsgN("[nativeloader] requirements: the RTX Remix tab failed: " .. tostring(problem)) end
    end
    control.Init = initWrapper
end

-- GMod opens its Problems window (from the warning sign) on its Lua errors if there are any, else on its Problems tab;
-- while one of this tab's warnings is on, on the RTX Remix tab instead of the Problems tab.
local function wrapOpen()
    local openPanel = rawget(_G, "OpenProblemsPanel")
    if not isfunction(openPanel) or openPanel == openWrapper then return end
    local original = openPanel
    openWrapper = function(...)
        lastWindow, lastTab = nil, nil
        original(...)
        local errors = rawget(_G, "ErrorLog")
        if warnings() > 0 and not (istable(errors) and next(errors) ~= nil) and IsValid(lastWindow) and lastTab
            and IsValid(lastWindow.Tabs) then
            lastWindow.Tabs:SetActiveTab(lastTab)
        end
    end
    OpenProblemsPanel = openWrapper
end

-- Opens GMod's Problems window on the RTX Remix tab; with "problems" (or true) on the tab GMod and the warnings pick, as
-- the main menu's warning sign does; with "gmod" on GMod's own Problems tab.
local function open(how)
    if not isfunction(rawget(_G, "OpenProblemsPanel")) then return false end
    lastWindow, lastTab = nil, nil
    OpenProblemsPanel()
    if IsValid(lastWindow) and IsValid(lastWindow.Tabs) and lastTab then
        if how == "gmod" then
            if isfunction(lastWindow.Tabs.SwitchToName) then lastWindow.Tabs:SwitchToName("#problems.problems") end
        elseif how ~= true and how ~= "problems" then
            lastWindow.Tabs:SetActiveTab(lastTab)
        end
        return true
    end
    return false
end

-- The Texture detail for the console: the level, what this start did about it, the warning's state.
local TEXTURE_NAMES = { [-1] = "Very High", [0] = "High", [1] = "Medium", [2] = "Low" }
local function levelName(level) return TEXTURE_NAMES[math.max(-1, math.min(level, 2))] end
local RAISE_TEXT = {
    pending = "being raised to High for this session", failed = "could not be raised to High",
    kept = "kept at the player's choice", changed = "changed by the player after the raise",
}
local function textureLine(texture)
    texture = texture or textureState()
    local parts = { string.format("texture detail mat_picmip %d (%s)", texture.level, levelName(texture.level)) }
    if texture.raise == "applied" and texture.raised then
        parts[#parts + 1] = string.format("raised from %d (%s) for this session", raise.from, levelName(raise.from))
    elseif RAISE_TEXT[texture.raise] then
        parts[#parts + 1] = RAISE_TEXT[texture.raise]
    end
    parts[#parts + 1] = texture.verdict ~= "below" and "no warning" or texture.dismissed and "warning dismissed"
        or "warning on the warning sign"
    return table.concat(parts, ", ")
end

-- The Texture detail can change while the menu runs (the game's video options, this start's raise): checked every
-- second, as GMod checks its own settings. A change of the level or of the raise is counted on the warning sign, shown
-- in an open RTX Remix tab and said on the console.
local textureSeen = {} -- its text: a field, not a local, since watchTexture first runs while this file loads
local function watchTexture()
    local texture = textureState()
    local seen = string.format("%d:%s", texture.level, texture.raise)
    if seen == textureSeen.text then return end
    local first = textureSeen.text == nil
    textureSeen.text = seen
    if first then return end
    MsgN("[nativeloader] requirements: " .. textureLine(texture))
    if IsValid(lastView) and isfunction(lastView.Refresh) then lastView.Refresh() else refreshBadge() end
end

-- A computer below the minimum in every part, for a look at the warning, its count on the warning sign and the
-- translations. Nothing measured, nothing kept: it lasts until "off" or the next start.
local SAMPLE = {
    windows = { major = 10, minor = 0, build = 19045 },
    processor = { name = "Intel(R) Core(TM) i5-8400 CPU @ 2.80GHz", vendor = "GenuineIntel", family = 6, model = 158, cores = 6, threads = 6 },
    memory = { installed = 8 * GIB, usable = 8 * GIB - 300 * MIB },
    graphics = { { name = "NVIDIA GeForce GTX 1660 SUPER", vendor = NVIDIA, dedicated = 6 * GIB - 150 * MIB } },
}
-- "on": the sample instead of this computer, counted on the warning sign (an open Problems window is closed, so the
-- sign shows; it opens the window as for a real warning); "dismiss": the sample's Dismiss, as its button does;
-- "off": this computer again. Returns whether it applied.
local function preview(mode)
    if mode == "off" then
        sample = nil
    elseif mode == "dismiss" then
        if not sample then return false end
        if not sample.dismissed then
            if IsValid(lastButton) and lastOwn == sample and isfunction(lastButton.DoClick) then
                lastButton.DoClick()
            else
                sample.dismissed = true
            end
        end
    else
        if IsValid(lastWindow) then lastWindow:Remove() end
        local sampleChecks, sampleVerdict = evaluate(SAMPLE)
        sample = { checks = sampleChecks, verdict = sampleVerdict, dismissed = false, sample = true }
    end
    refreshBadge()
    return true
end

local function describe()
    local parts = {}
    local w = istable(facts.windows) and facts.windows or {}
    local p = istable(facts.processor) and facts.processor or {}
    local m = istable(facts.memory) and facts.memory or {}
    parts[#parts + 1] = "facts from the " .. tostring(facts.source) .. (factsProblem and (" (" .. factsProblem .. ")") or "")
    parts[#parts + 1] = string.format("Windows %s.%s build %s", tostring(w.major or "?"), tostring(w.minor or "?"), tostring(w.build or "?"))
    parts[#parts + 1] = string.format("%s (%s, family %s, model %s, %s cores, %s threads)", tostring(p.name or "?"),
        tostring(p.vendor or "?"), tostring(p.family or "?"), tostring(p.model or "?"), tostring(p.cores or "?"), tostring(p.threads or "?"))
    parts[#parts + 1] = string.format("memory %d MiB installed, %d MiB usable", math.floor((tonumber(m.installed) or 0) / MIB),
        math.floor((tonumber(m.usable) or 0) / MIB))
    for _, adapter in ipairs(istable(facts.graphics) and facts.graphics or {}) do
        if istable(adapter) then
            parts[#parts + 1] = string.format("%s (vendor 0x%04X, %d MiB)", tostring(adapter.name), tonumber(adapter.vendor) or 0,
                math.floor((tonumber(adapter.dedicated) or 0) / MIB))
        end
    end
    local verdicts = {}
    for _, check in ipairs(checks) do verdicts[#verdicts + 1] = check.key .. " " .. check.verdict end
    parts[#parts + 1] = "verdict " .. verdict .. " (" .. table.concat(verdicts, ", ") .. ")"
    parts[#parts + 1] = "warning " .. (verdict ~= "below" and "none" or dismissed() and "dismissed" or "on the warning sign")
    if sample then parts[#parts + 1] = "previewing a sample computer" .. (sample.dismissed and " (dismissed)" or "") end
    parts[#parts + 1] = textureLine()
    local ids = {}
    for _, id in ipairs(HIDDEN) do if hidden[id] ~= nil then ids[#ids + 1] = id end end
    parts[#parts + 1] = "GMod's warnings left out: " .. (#ids > 0 and table.concat(ids, ", ") or "none")
    -- What GMod's own Problems tab lists now, by id (a hardware problem's id is its text).
    local listed = {}
    local problems = rawget(_G, "Problems")
    if istable(problems) then
        for id in pairs(problems) do listed[#listed + 1] = tostring(id) end
        table.sort(listed)
    end
    parts[#parts + 1] = "GMod's problems: " .. (#listed > 0 and table.concat(listed, ", ") or "none")
    return table.concat(parts, "; ")
end

NativeLoaderRequirements = {}
NativeLoaderRequirements.Evaluate = evaluate
NativeLoaderRequirements.GraphicsModel = graphicsModel
NativeLoaderRequirements.IntelGeneration = intelGeneration
function NativeLoaderRequirements.Facts() return facts end
function NativeLoaderRequirements.Checks() return checks, verdict end
function NativeLoaderRequirements.Hidden() return hidden end
function NativeLoaderRequirements.Warning() return warningOn() end
function NativeLoaderRequirements.TextureDetail() return textureState() end
function NativeLoaderRequirements.Warnings() return warnings() end
NativeLoaderRequirements.Open = open
NativeLoaderRequirements.Preview = preview

-- The raise first, so the warning sign never counts a Texture detail that is being raised.
local raisedOk, raiseProblem = pcall(raiseTextureDetail)
if not raisedOk then MsgN("[nativeloader] requirements: Texture detail could not be raised: " .. tostring(raiseProblem)) end
for _, step in ipairs({ { wrapProblems, "GMod's warnings" }, { wrapWindow, "GMod's Problems window" },
                        { wrapOpen, "GMod's Problems window" }, { refreshBadge, "the main menu's warning sign" } }) do
    local ok, problem = pcall(step[1])
    if not ok then MsgN("[nativeloader] requirements: " .. step[2] .. " could not be wrapped: " .. tostring(problem)) end
end
-- GMod's menu Lua can be loaded again (menu_reload) and define its functions and main menu anew: wrap them again, and
-- give a new main menu the warnings' count.
timer.Create("NativeLoaderRequirementsWrap", 5, 0, function()
    pcall(wrapProblems)
    pcall(wrapWindow)
    pcall(wrapOpen)
    local menu = rawget(_G, "pnlMainMenu")
    if IsValid(menu) and (menu ~= badgeMenu or menu.SetProblemCount ~= badgeWrapper) then pcall(refreshBadge) end
end)
pcall(watchTexture)
timer.Create("NativeLoaderTextureDetail", 1, 0, function() pcall(watchTexture) end)
MsgN("[nativeloader] requirements: " .. describe())

if concommand and concommand.Add then
    concommand.Add("nativeloader_requirements", function()
        MsgN("[nativeloader] requirements: " .. describe())
    end, nil, "Print this computer's facts against RTX Remix's minimum specification, the Texture detail and the warnings' state")
    concommand.Add("nativeloader_requirements_reset", function()
        cookie.Set(COOKIE, "")
        cookie.Set(TEXTURE_COOKIE, "")
        cookie.Set(KEPT_COOKIE, "")
        refreshBadge()
        MsgN("[nativeloader] requirements: " .. describe())
    end, nil, "Count the minimum specification and Texture detail warnings again after Dismiss, and raise a kept Texture detail at the next start")
    concommand.Add("nativeloader_requirements_open", function(_, _, args)
        local how = tostring(args and args[1] or "")
        if how ~= "problems" and how ~= "gmod" then how = "" end
        local said = { problems = " as the warning sign opens it", gmod = " on GMod's own Problems tab" }
        MsgN("[nativeloader] requirements: the Problems window " .. (open(how) and "opened" or "could not be opened")
            .. (said[how] or " on the RTX Remix tab"))
    end, nil, "Open GMod's Problems window on its RTX Remix tab; 'problems' as the warning sign opens it; 'gmod' on GMod's Problems tab")
    concommand.Add("nativeloader_requirements_preview", function(_, _, args)
        local mode = tostring(args and args[1] or "on")
        if mode ~= "off" and mode ~= "dismiss" then mode = "on" end
        local applied = preview(mode)
        local said = { on = "a sample computer below the minimum, counted on the warning sign", dismiss = "the sample's warning dismissed",
                       off = "preview ended" }
        MsgN("[nativeloader] requirements: preview: " .. (applied and said[mode] or "no sample to dismiss") .. "; " .. describe())
    end, nil, "Show a sample computer below the minimum on the warning sign and in the RTX Remix tab; 'dismiss' or 'off'")
end
