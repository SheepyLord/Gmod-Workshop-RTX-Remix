-- The loader update notice (ADR 0394): when the RTX package delivers a newer loader than the one that started this game,
-- the update installs by itself by default. The RTX client module gives the consent the loader's own update window gives
-- on Install (its own review and consent code, for the loaders it knows), and the loader does the rest when the game
-- closes. A box in the main menu's right-hand column says so, with what is new in a few short lines, Don't install, and
-- a choice to install loader updates automatically or not. With that choice off it offers Install instead. The loader's
-- own reminder is not shown while this box handles the update. The RTX client module runs this once in the menu realm of
-- an RTX start (ADR 0133); its private API (loader_update_*) exists only while the companion's menu scripts run.
-- Edit the English text below; its translations are in companion/i18n/<language>.po. Documented in loader_update.lua.md.
if not MENU_DLL or NativeLoaderUpdateNotice then return end

local api = rawget(_G, "__NATIVELOADER_MENU_API")
if not istable(api) then return end
local read = isfunction(api.read) and api.read or nil
local getState, startInstall, startWithdraw = api.loader_update_state, api.loader_update_install, api.loader_update_withdraw
local getChoices, choose = api.loader_update_choices, api.loader_update_choose
if not (isfunction(getState) and isfunction(startInstall) and isfunction(startWithdraw) and isfunction(getChoices) and
        isfunction(choose)) then
    return
end
local function N(text) return text end

-- What is new in each release, a few short lines a player understands at a glance. Add the lines of a release before
-- the RTX package delivers it; a version without lines shows none.
local WHATS_NEW = {
    ["1.0.5"] = {
        N"wsock32.dll only hands the start to winmm.dll now, so Windows Defender no longer mistakes it for a threat.",
    },
    ["1.1.0"] = {
        N"Switching Steam accounts, or a full check of your RTX content, takes seconds instead of up to an hour, and no longer rewrites gigabytes on your disk.",
        N"Ready for the RTX package's coming format, which Garry's Mod reads by itself: the switch will not unpack everything again.",
        N"Runs on Linux with Proton.",
        N"Accepts larger content packs, such as maps with thousands of textures.",
    },
    ["1.1.1"] = {
        N"Supported textures and character data now load directly from Workshop downloads to save space.",
        N"The first check can take several minutes. Later starts reuse the checks for unchanged packs.",
        N"ReShade can find your settings on the first launch and keeps your Vulkan search paths.",
        N"Startup and updates work more reliably on busy PCs and with long game folder paths.",
    },
}

local TEXT = {
    title = N"RTX Remix loader update: %s",
    preparing = N"Getting the update ready...",
    approved = N"It will be installed when you close Garry's Mod.",
    offered = N"A new loader is ready to install. It is installed when you close Garry's Mod.",
    failed = N"The update could not be prepared: %s",
    withdrawn = N"Not installed. You can install it later with Check for a loader update in the RTX Remix diagnostics.",
    whats_new = N"What's new",
    dont_install = N"Don't install",
    ok = N"OK",
    install = N"Install",
    not_now = N"Not now",
    skip = N"Skip this version",
    review = N"Review update",
    automatic = N"Install loader updates automatically",
}

-- The loader's own reminder keeps the player's "Don't remind me about <version>" in this cookie (menu_choices.lua). A
-- version there is not installed by itself either; the x86-64 notice (branch_notice.lua, which runs before this script)
-- sets it for a release a loader does not need (1.0.5 for a whole 1.0.4).
local IGNORED_COOKIE = "nativeloader.loader-update-ignored"

local ALIASES = { zh = "zh-CN", ["zh-cn"] = "zh-CN", ["zh-tw"] = "zh-TW" }
local catalog
-- As the other menu notices: the companion's language is a client convar the menu realm cannot see, so the companion
-- keeps a copy in data/nativeloader_companion/language.txt (nativeloader/i18n.lua).
local function language()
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
local function L(text, code)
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
-- A translation that string.format refuses (a stray "%") falls back to the English text, said once in the console.
local formatFailed = false
local function format(text, code, ...)
    local ok, result = pcall(string.format, L(text, code), ...)
    if ok then return result end
    if not formatFailed then
        formatFailed = true
        MsgN("[nativeloader] loader update notice: the " .. code .. " translation cannot be formatted (" .. tostring(result) .. "); English is shown")
    end
    return string.format(text, ...)
end

-- This start's own report: its session token (the loader's reminder asks for it) and nothing else.
local function sessionToken()
    local ok, text = pcall(file.Read, "native-loader/status.json", "DATA")
    if not ok or not isstring(text) or #text > 8 * 1024 * 1024 then return nil end
    local status = util.JSONToTable(text)
    local token = istable(status) and status.schema == 1 and status.session_token
    return isstring(token) and #token > 0 and #token <= 128 and token or nil
end

local function ignoredByCookie(version)
    return cookie and isfunction(cookie.GetString) and cookie.GetString(IGNORED_COOKIE, "") == version
end
local function remember(version)
    if cookie and isfunction(cookie.Set) then cookie.Set(IGNORED_COOKIE, version) end
end
local function declined(choices, version)
    if ignoredByCookie(version) then return true end
    for _, item in ipairs(istable(choices) and choices.declined or {}) do
        if item == version then return true end
    end
    return false
end

-- What the box shows: "preparing", "approved", "offered", "failed", "withdrawn", or nil for no box.
local mode, version
-- `message`: what went wrong, `script`: what the page was last given. Fields, not locals: they are set while this file
-- loads and again later, and such a store into a local can lose its value (a defect of the game's LuaJIT).
local told = {}
local hidden = false
local previewing = false -- nativeloader_loader_update_preview: shown for a screenshot, its buttons only hide it
local why = "not decided"
local state0 = getState()
-- Installs by itself only when the module says so: on for a player who has not chosen, off when the file that holds the
-- choices is there and does not say what they are (ADR 0454); the box then offers Install.
local choices = getChoices()
local automatic = istable(choices) and choices.automatic == true

-- Decided once, when the script runs: what this start does about the update.
if not istable(state0) then
    why = "the RTX client module gave no state"
elseif state0.why_not ~= "" then
    why = "not through this module: " .. tostring(state0.why_not)
elseif state0.journal == "pending" then
    -- An approval waits for the game to close (an earlier start's, or the loader's own window's).
    mode, version, why = "approved", state0.journal_version, "an approved update waits for the exit"
elseif state0.journal ~= "none" then
    why = "an update is being installed or tested (" .. tostring(state0.journal) .. ")"
elseif not state0.can_install then
    why = tostring(state0.no_offer)
elseif declined(choices, state0.offered) then
    why = "the player declined " .. state0.offered
else
    version = state0.offered
    if automatic then
        mode, why = "preparing", "installing " .. version .. " by itself"
        if not startInstall() then mode, told.message = "failed", "the install could not start" end
    else
        mode = "offered"
        why = istable(choices) and choices.known == false and
            "native-loader/update-choices.json does not say what the player chose, so nothing installs by itself: " .. version .. " is offered" or
            "automatic installs are off: " .. version .. " is offered"
    end
end
-- While this box handles the update the loader's own reminder stays away for this start: it shows only when its state
-- says this session has not seen an update (menu_choices.lua), and this script runs before it asks.
if mode then
    local token = sessionToken()
    if token then rawset(_G, "NativeLoaderUpdateSession", token) end
end

local function lines(code)
    local out = {}
    for _, text in ipairs(WHATS_NEW[version] or {}) do out[#out + 1] = L(text, code) end
    return out
end

-- What the page shows, in the player's language. Plain strings and lists only: the page builds it with textContent.
local function content(code)
    local status, buttons = "", {}
    if mode == "preparing" then
        status = L(TEXT.preparing, code)
        buttons[#buttons + 1] = { id = "dont", label = L(TEXT.dont_install, code), primary = false }
    elseif mode == "approved" then
        status = L(TEXT.approved, code)
        buttons[#buttons + 1] = { id = "ok", label = L(TEXT.ok, code), primary = true }
        buttons[#buttons + 1] = { id = "dont", label = L(TEXT.dont_install, code), primary = false }
    elseif mode == "offered" then
        status = L(TEXT.offered, code)
        buttons[#buttons + 1] = { id = "install", label = L(TEXT.install, code), primary = true }
        buttons[#buttons + 1] = { id = "ok", label = L(TEXT.not_now, code), primary = false }
        buttons[#buttons + 1] = { id = "skip", label = L(TEXT.skip, code), primary = false }
    elseif mode == "failed" then
        status = format(TEXT.failed, code, tostring(told.message or "?"))
        if istable(NativeLoaderRTXClient) and isfunction(NativeLoaderRTXClient.ReviewUpdate) then
            buttons[#buttons + 1] = { id = "review", label = L(TEXT.review, code), primary = true }
        end
        buttons[#buttons + 1] = { id = "ok", label = L(TEXT.ok, code), primary = false }
    elseif mode == "withdrawn" then
        status = L(TEXT.withdrawn, code)
        buttons[#buttons + 1] = { id = "ok", label = L(TEXT.ok, code), primary = true }
    end
    local news = mode ~= "withdrawn" and lines(code) or {}
    return {
        off = hidden or mode == nil,
        title = format(TEXT.title, code, tostring(version or "?")),
        status = status,
        news_title = #news > 0 and L(TEXT.whats_new, code) or "",
        news = news,
        buttons = buttons,
        automatic = automatic,
        automatic_label = L(TEXT.automatic, code),
    }
end

-- The page's half (plain ES5: CEF and Awesomium). One box in the main menu's right-hand column, on the home page only
-- and not over a game, placed as the x86-64 notice places its box (under the game's warning, else at the end of the
-- news column, else at a fixed place on the right) and above that notice when both show. Buttons ask the menu Lua by
-- name; the page never gives Lua an address.
local PAGE = [[
(function (config) {
  var self = window.NativeLoaderUpdateNotice;
  if (self) { self.set(config); return; }
  if (!window.document || typeof document.createElement !== 'function' || typeof window.setInterval !== 'function') return;
  self = window.NativeLoaderUpdateNotice = {};
  var current = null, box = null, built = '';
  function home() {
    var hash = window.location && window.location.hash;
    return !hash || hash === '#' || hash === '#/';
  }
  function inGame() { return !!(window.gScope && window.gScope.InGame); }
  function shown(el) { return !!(el && el.offsetParent !== null && el.offsetHeight > 0); }
  function remove() { if (box && box.parentNode) box.parentNode.removeChild(box); }
  function ask(id) {
    try {
      if (window.lua && typeof window.lua.Run === 'function')
        window.lua.Run('if NativeLoaderUpdateNotice then NativeLoaderUpdateNotice.Open(%s) end', id);
    } catch (e) { }
  }
  function node(tag, parent, text) {
    var child = document.createElement(tag);
    if (text) child.textContent = text;
    child.style.display = 'block'; child.style.cssFloat = 'none'; child.style.margin = '0'; child.style.padding = '0';
    parent.appendChild(child);
    return child;
  }
  function build() {
    var c = current;
    box = document.createElement('div');
    box.id = 'native-loader-update-notice';
    var s = box.style;
    s.display = 'block'; s.boxSizing = 'border-box'; s.textAlign = 'left'; s.color = '#111';
    s.background = 'rgb(236, 255, 242)'; s.border = '2px solid #2f9e5a'; s.borderRadius = '8px';
    s.padding = '10px'; s.lineHeight = '1.4'; s.cursor = 'default'; s.zIndex = '42';
    var title = node('div', box, c.title);
    title.style.fontWeight = 'bold'; title.style.color = '#1d6b3b'; title.style.marginBottom = '6px';
    if (c.status) node('div', box, c.status);
    if (c.news_title && c.news.length) {
      var heading = node('div', box, c.news_title);
      heading.style.fontWeight = 'bold'; heading.style.marginTop = '6px';
      for (var i = 0; i < c.news.length; i++) {
        var item = node('div', box, '• ' + c.news[i]);
        item.style.margin = '2px 0 0 8px';
      }
    }
    var actions = node('div', box);
    actions.style.marginTop = '4px';
    for (var j = 0; j < c.buttons.length; j++) {
      (function (entry) {
        var b = document.createElement('button');
        b.type = 'button'; b.textContent = entry.label;
        b.setAttribute('data-id', entry.id);
        var t = b.style;
        t.font = 'inherit'; t.fontWeight = 'bold'; t.cursor = 'pointer'; t.margin = '6px 8px 0 0';
        t.padding = '4px 10px'; t.borderRadius = '4px'; t.color = '#fff';
        t.border = '1px solid ' + (entry.primary ? '#1d6b3b' : '#3d4652');
        t.background = entry.primary ? '#2f9e5a' : '#5b6573';
        b.onclick = function () { ask(entry.id); };
        actions.appendChild(b);
      })(c.buttons[j]);
    }
    var choice = node('label', box);
    choice.style.marginTop = '6px'; choice.style.cursor = 'pointer'; choice.style.fontSize = '90%';
    var tick = document.createElement('input');
    tick.type = 'checkbox'; tick.checked = !!c.automatic; tick.style.marginRight = '6px';
    tick.setAttribute('data-id', 'automatic');
    tick.onclick = function () { ask(tick.checked ? 'automatic-on' : 'automatic-off'); };
    choice.appendChild(tick);
    choice.appendChild(document.createTextNode(c.automatic_label));
  }
  function flow(width, anchor) {
    var s = box.style;
    s.position = 'relative'; s.right = ''; s.top = ''; s.clear = 'both';
    s.width = Math.max(240, width) + 'px';
    s.marginTop = anchor ? '10px' : '22px';
    var size = '';
    try { if (anchor && window.getComputedStyle) size = window.getComputedStyle(anchor).fontSize || ''; } catch (e) { }
    s.fontSize = size || 'larger';
  }
  function fixed() {
    var s = box.style;
    s.position = 'fixed'; s.right = '50px'; s.top = '75px'; s.clear = ''; s.marginTop = '0'; s.fontSize = 'larger';
    s.width = Math.max(240, Math.min(512, (Number(window.innerWidth) || 612) - 100)) + 'px';
  }
  function fit() {
    box.style.maxHeight = ''; box.style.overflowY = '';
    var top = box.getBoundingClientRect().top, room = Number(window.innerHeight) - top - 8;
    if (room > 0 && box.offsetHeight > room) { box.style.maxHeight = Math.max(120, room) + 'px'; box.style.overflowY = 'auto'; }
  }
  function place() {
    if (!current || current.off || !home() || inGame() || !document.body) { remove(); return; }
    var signature = JSON.stringify(current);
    if (!box || built !== signature) { remove(); build(); built = signature; }
    var branch = document.getElementById('native-loader-branch-notice');
    var anchor = document.querySelector('.news_disclaimer'), news = document.querySelector('.news'), where;
    if (shown(branch) && branch.parentNode) {
      if (branch.previousSibling !== box) branch.parentNode.insertBefore(box, branch);
      if (branch.style.position === 'fixed') {
        fixed(); box.style.top = '75px'; branch.style.top = (75 + box.offsetHeight + 10) + 'px'; where = 'fixed';
      } else {
        flow(branch.offsetWidth, anchor); where = 'above-branch';
      }
    } else if (shown(anchor)) {
      if (anchor.nextSibling !== box) anchor.parentNode.insertBefore(box, anchor.nextSibling);
      flow(anchor.offsetWidth, anchor); where = 'below';
    } else if (shown(news)) {
      if (box.parentNode !== news || news.lastChild !== box) news.appendChild(box);
      flow(news.offsetWidth, null); where = 'news';
    } else {
      if (box.parentNode !== document.body) document.body.appendChild(box);
      fixed(); where = 'fixed';
    }
    box.setAttribute('data-place', where);
    fit();
  }
  self.set = function (value) { if (value && typeof value === 'object') current = value; self.place(); };
  self.place = function () { try { place(); } catch (e) { try { remove(); } catch (f) { } } };
  window.setInterval(self.place, 500);
  self.set(config);
})]]

local function json(value) return util.TableToJSON(value) end

local TIMER = "NativeLoaderUpdateNotice"
local failed = false -- a build that raised, said once

-- Every second while the box is wanted: the work's state is read again, and the page is given the box's text when it
-- changed (built again for a language chosen meanwhile). Nothing while a game runs or the page loads.
local function follow()
    if mode == "preparing" and not previewing then
        local s = getState()
        if istable(s) then
            if s.work == "approved" then
                mode = "approved"
            elseif s.work == "failed" then
                mode, told.message = "failed", s.message ~= "" and s.message or "?"
            end
        end
    end
end
local function install()
    follow()
    if hidden or (isfunction(IsInGame) and IsInGame()) then return end
    if not IsValid(pnlMainMenu) or not isfunction(pnlMainMenu.Call) then return end
    local html = pnlMainMenu.HTML
    if IsValid(html) and isfunction(html.IsLoading) and html:IsLoading() then return end
    local ok, built = pcall(content, language())
    if not ok then
        if not failed then
            failed = true
            MsgN("[nativeloader] loader update notice failed: " .. tostring(built))
        end
        return
    end
    local script = PAGE .. "(" .. json(built) .. ")"
    if script == told.script then
        pnlMainMenu:Call("if (window.NativeLoaderUpdateNotice) window.NativeLoaderUpdateNotice.place();")
        return
    end
    told.script = script
    pnlMainMenu:Call(script)
end

local function hide()
    hidden = true
    if timer and isfunction(timer.Remove) then timer.Remove(TIMER) end
    if IsValid(pnlMainMenu) and isfunction(pnlMainMenu.Call) then
        pnlMainMenu:Call("if (window.NativeLoaderUpdateNotice) { window.NativeLoaderUpdateNotice.set({ off: true }); }")
    end
end

NativeLoaderUpdateNotice = {}
function NativeLoaderUpdateNotice.Status()
    local s = getState()
    return mode, version, why, istable(s) and s or nil, automatic
end
-- What the page's buttons ask for, by name.
function NativeLoaderUpdateNotice.Open(which)
    if not mode or hidden then return end
    if previewing then
        -- A preview installs, withdraws and stores nothing: every button hides it.
        if which ~= "automatic-on" and which ~= "automatic-off" then hide() end
        return
    end
    if which == "ok" then
        hide()
    elseif which == "automatic-on" or which == "automatic-off" then
        automatic = which == "automatic-on"
        if not choose(automatic) then
            MsgN("[nativeloader] loader update notice: the choice could not be saved; native-loader/update-choices.json cannot be read or written")
        end
    elseif which == "dont" and (mode == "preparing" or mode == "approved") and version then
        -- Declined for good: this version is neither installed by itself nor offered again; an approval is withdrawn.
        choose(automatic, version)
        remember(version)
        local function withdraw()
            local s = getState()
            if istable(s) and s.work == "installing" then return false end
            if istable(s) and s.journal == "pending" then startWithdraw() end
            return true
        end
        if not withdraw() and timer and isfunction(timer.Create) then
            -- The consent is still being written: withdraw it as soon as it is done.
            timer.Create(TIMER .. ".Withdraw", 0.5, 120, function()
                if withdraw() then timer.Remove(TIMER .. ".Withdraw") end
            end)
        end
        mode = "withdrawn"
    elseif which == "install" and mode == "offered" and version then
        mode = "preparing"
        if not startInstall() then mode, told.message = "failed", "the install could not start" end
    elseif which == "skip" and mode == "offered" and version then
        choose(automatic, version)
        remember(version)
        hide()
    elseif which == "review" and mode == "failed" then
        if istable(NativeLoaderRTXClient) and isfunction(NativeLoaderRTXClient.ReviewUpdate) then
            NativeLoaderRTXClient.ReviewUpdate()
        end
        hide()
    end
    install()
end

if concommand and concommand.Add then
    concommand.Add("nativeloader_loader_update_status", function()
        local s = getState() or {}
        local c = getChoices() or {}
        MsgN(string.format("[nativeloader] loader update notice: %s; version %s; why: %s; work %s %s %s; journal %s %s; loader %s; offered %s; automatic %s; declined %s",
            mode and (hidden and (mode .. ", hidden") or mode) or "no box", tostring(version), why,
            tostring(s.work), tostring(s.version), tostring(s.message), tostring(s.journal), tostring(s.journal_version),
            tostring(s.loader), tostring(s.offered), tostring(c.automatic), table.concat(istable(c.declined) and c.declined or {}, ",")))
    end, nil, "Print what the loader update notice does in this start, and why")
    -- For screenshots and tests: the box for the delivered version (or the one named) in this start, in the state named
    -- (approved, preparing, offered, failed), whatever this start decided. It installs, withdraws and stores nothing.
    concommand.Add("nativeloader_loader_update_preview", function(_, _, args)
        if mode and not previewing then
            MsgN("[nativeloader] loader update preview: the box already shows (" .. mode .. ")")
            return
        end
        local named = istable(args) and isstring(args[1]) and args[1]:match("^%d+%.%d+%.%d+$") and args[1] or nil
        local offered = istable(state0) and isstring(state0.offered) and state0.offered ~= "" and state0.offered or nil
        local wanted = istable(args) and args[2] or nil
        previewing, hidden = true, false
        version = named or offered or "1.1.1"
        mode = (wanted == "preparing" or wanted == "offered" or wanted == "failed") and wanted or "approved"
        told.message = mode == "failed" and "The release asset is missing." or nil
        told.script = nil
        MsgN("[nativeloader] loader update preview: " .. mode .. " " .. version)
        install()
        timer.Create(TIMER, 1, 0, install)
    end, nil, "Show the loader update box in this start (for screenshots): [version] [approved|preparing|offered|failed]")
end

if mode then
    install()
    timer.Create(TIMER, 1, 0, install)
end
