-- The notice for players on Garry's Mod's x86-64 beta (ADR 0322): Garry's Mod is retiring that branch, and RTX Remix for
-- Garry's Mod runs on the Default Public Version's 64-bit game from the loader named below. A box in the main menu's
-- right-hand column, directly under the game's own warning about the x86-64 beta, always open on the main menu: what to
-- do in three steps, a button to the loader's release page on GitHub and, when MIRROR_CN holds a link, one to a download
-- for players in China. The RTX client module (gmsv_nlrtxclient) runs this once in the menu realm of an RTX start
-- (ADR 0133), with any loader from 0.10.0 on, the released 0.16.0 included: the page's half below is the game's own
-- HTML page, reached through pnlMainMenu:Call, as the multiplayer notice does it.
-- Edit the English text below; its translations are in companion/i18n/<language>.po. Documented in branch_notice.lua.md.
if not MENU_DLL or NativeLoaderBranchNotice then return end

local api = rawget(_G, "__NATIVELOADER_MENU_API")
local read = istable(api) and isfunction(api.read) and api.read or nil
local function N(text) return text end

-- The first loader release that runs on the Default Public Version's 64-bit game (ADR 0308). The notice waits until the
-- package's record of the latest release (resource/loader-release.json, the one record the update reminder reads too)
-- names this version or a newer one: a package published before that release shows nothing.
local FIRST_DEFAULT_BRANCH_LOADER = "1.0.4"
-- A download page for players in China (a Baidu link the maintainer uploads by hand), filled in at the release. Empty:
-- no second button. Only a https://pan.baidu.com/ address is used. It cannot live in loader-release.json: loader 0.16.0
-- and the client reminder accept that record only with exactly its two fields, and a third would turn their reminder off.
local MIRROR_CN = ""

-- Releases that a player of an earlier one need not take (ADR 0324). Loader 1.0.5 changed only how wsock32.dll starts the
-- loader, after Windows Defender took 1.0.4's wsock32.dll for a trojan: a 1.0.4 whose wsock32.dll is still in bin\win64
-- works on both branches. Loader 1.0.4's own main-menu reminder shows whenever the record names a newer release, so
-- this script, which the RTX client module runs before that reminder reads its state, makes for such a player the
-- choice the reminder's "Don't remind me about 1.0.5" makes: its cookie. Check for a loader update still offers it.
-- A 1.0.4 without its wsock32.dll is reminded, and the notice below shows it the download step.
local NOT_NEEDED = { [FIRST_DEFAULT_BRANCH_LOADER] = { ["1.0.5"] = true } }
local IGNORED_COOKIE = "nativeloader.loader-update-ignored" -- the loader's own reminder reads it (menu_choices.lua)

local RECORD_PATH = "garrysmod/addons/nativeloader/resource/loader-release.json"
local RELEASE_URL = "https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v"
-- The main button: the project's latest release on GitHub, as the user asked ("GitHub latest release link (as the main
-- one)"). The record only decides whether the notice shows.
local LATEST_URL = "https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/latest"

local TEXT = {
    title = N"RTX Remix for Garry's Mod: moving to the Default Public Version",
    intro = N"Garry's Mod is retiring the x86-64 beta. RTX Remix for Garry's Mod now runs on the 64-bit game of the Default Public Version, with the new loader. To move over:",
    download = N"Download the new loader from its release page and put its files into bin\\win64 in your Garry's Mod folder, as the page says.",
    branch = N"In Steam, open Garry's Mod's Properties, then Betas, and set Beta Participation to None (the Default Public Version).",
    start = N"Start the 64-bit game (gmod_win64.exe in your Garry's Mod folder). RTX Remix does not run in the 32-bit game.",
    ready = N"Your loader (%s) already runs on the Default Public Version: there is nothing to download.",
    keeps = N"Your installed loader keeps working on the x86-64 beta until Garry's Mod removes that beta. Your settings, add-ons and saves stay as they are.",
    release = N"Download the new loader (GitHub)",
    mirror = N"Download in China (Baidu)",
    hide = N"Hide until the next start",
}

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

-- Semantic versions as the update reminder compares them (autorun/client/nativeloader.lua): no build metadata, no
-- leading zeros, numbers of any length compared as decimal strings.
local function decimal(a, b)
    if #a ~= #b then return #a < #b and -1 or 1 end
    return a == b and 0 or a < b and -1 or 1
end
local function version(value)
    if type(value) ~= "string" or #value > 128 then return nil end
    local core, pre = value:match("^([0-9]+%.[0-9]+%.[0-9]+)%-([0-9A-Za-z%.%-]+)$")
    core = core or value:match("^([0-9]+%.[0-9]+%.[0-9]+)$")
    if not core then return nil end
    local result = { core = {}, pre = {} }
    for n in core:gmatch("[^%.]+") do
        if #n > 1 and n:sub(1, 1) == "0" then return nil end
        result.core[#result.core + 1] = n
    end
    if pre then
        if pre:sub(1, 1) == "." or pre:sub(-1) == "." or pre:find("..", 1, true) then return nil end
        for n in pre:gmatch("[^%.]+") do
            if n:match("^%d+$") and #n > 1 and n:sub(1, 1) == "0" then return nil end
            result.pre[#result.pre + 1] = n
        end
    end
    return result
end
local function compare(a, b)
    for i = 1, 3 do local c = decimal(a.core[i], b.core[i]) if c ~= 0 then return c end end
    if #a.pre == 0 or #b.pre == 0 then return #a.pre == #b.pre and 0 or #a.pre == 0 and 1 or -1 end
    for i = 1, math.min(#a.pre, #b.pre) do
        local x, y = a.pre[i], b.pre[i]
        local xn, yn = x:match("^%d+$") ~= nil, y:match("^%d+$") ~= nil
        local c = xn and yn and decimal(x, y) or xn ~= yn and (xn and -1 or 1) or (x == y and 0 or x < y and -1 or 1)
        if c ~= 0 then return c end
    end
    return #a.pre == #b.pre and 0 or #a.pre < #b.pre and -1 or 1
end
local THRESHOLD = version(FIRST_DEFAULT_BRANCH_LOADER)

-- The x86-64 beta's own game, from what is on disk: GMod's BRANCH says "x86-64" in the Default Public Version's 64-bit
-- game too (RESEARCH.md, ADR 0309), so the layout decides. The x86-64 beta keeps its Lua engine in bin/win64; the
-- default, prerelease and dev branches keep it in garrysmod/bin/win64 (cl_rtx.lua's loadNative reads the same file).
-- Anything else, or a check that fails, is "not the x86-64 beta".
local function branchState()
    if rawget(_G, "BRANCH") ~= "x86-64" then return "branch " .. tostring(rawget(_G, "BRANCH")) end
    if not (file and isfunction(file.Exists)) then return "no file library" end
    local okOld, old = pcall(file.Exists, "bin/win64/lua_shared.dll", "BASE_PATH")
    local okNew, new = pcall(file.Exists, "garrysmod/bin/win64/lua_shared.dll", "BASE_PATH")
    if not okOld or not okNew then return "layout unreadable" end
    if new == true then return "default branch layout" end
    if old ~= true then return "unknown layout" end
    return "x86-64"
end

-- The package's record of the latest loader release, read from its deployed file (a physical path, never a mounted
-- add-on's alias) and checked as the update reminder checks it: two fields, a version, the release's own URL.
local function releaseRecord()
    if not (file and isfunction(file.Open)) then return nil, "no file library" end
    local ok, f = pcall(file.Open, RECORD_PATH, "rb", "BASE_PATH")
    if not ok or not f then return nil, "record missing" end
    local size = f:Size()
    if type(size) ~= "number" or size < 0 or size > 1024 then f:Close() return nil, "record too large" end
    local bytes = f:Read(size)
    f:Close()
    if type(bytes) ~= "string" or #bytes ~= size then return nil, "record unreadable" end
    local a, av, b, bv = bytes:match('^%s*{%s*"([a-z]+)"%s*:%s*"([^"\\%c]*)"%s*,%s*"([a-z]+)"%s*:%s*"([^"\\%c]*)"%s*}%s*$')
    if not a or a == b then return nil, "record not valid" end
    local fields = { [a] = av, [b] = bv }
    if not fields.version or not fields.url or not version(fields.version) or fields.url ~= RELEASE_URL .. fields.version then
        return nil, "record not valid"
    end
    return { version = fields.version, url = fields.url }
end

-- The loader this start ran, from its own report; nil when it cannot be read (then the download step is shown).
local function installedLoader()
    local ok, text = pcall(file.Read, "native-loader/status.json", "DATA")
    if not ok or not isstring(text) or #text > 8 * 1024 * 1024 then return nil end
    local status = util.JSONToTable(text)
    local value = istable(status) and status.schema == 1 and status.loader_version
    return version(value) and value or nil
end

local function mirror()
    if type(MIRROR_CN) ~= "string" or #MIRROR_CN > 512 then return nil end
    if not MIRROR_CN:match("^https://pan%.baidu%.com/[%w%-%._~/%?=&]+$") then return nil end
    return MIRROR_CN
end

-- The loader's second file in this game (ADR 0308): the default branch's 64-bit game starts the loader through it.
-- Windows Defender removed loader 1.0.4's; without it a loader from 1.0.4 on runs on the x86-64 beta only.
local function wsock32InPlace()
    if not (file and isfunction(file.Exists)) then return false end
    local ok, present = pcall(file.Exists, "bin/win64/wsock32.dll", "BASE_PATH")
    return ok and present == true
end
-- A loader that runs on the Default Public Version: from FIRST_DEFAULT_BRANCH_LOADER on, with its wsock32.dll in place.
local function runsThere(value)
    return value ~= nil and compare(version(value), THRESHOLD) >= 0 and wsock32InPlace()
end

-- See NOT_NEEDED: what this start did about the loader's own reminder, for the status command.
local function settleNotNeeded(record, running)
    local skip = record and running and NOT_NEEDED[running] and NOT_NEEDED[running][record.version]
    if not skip then return "not needed for this loader and record: no" end
    if not wsock32InPlace() then return "no: bin/win64/wsock32.dll is missing" end
    if not (cookie and isfunction(cookie.GetString) and isfunction(cookie.Set)) then return "no cookie library" end
    if cookie.GetString(IGNORED_COOKIE, "") ~= record.version then cookie.Set(IGNORED_COOKIE, record.version) end
    return "not needed: " .. running .. " is not reminded of " .. record.version
end

-- On every branch: loader 1.0.4's reminder shows on both.
local record, recordWhy = releaseRecord()
local running = record and installedLoader() or nil
local reminder = settleNotNeeded(record, running)

-- Whether the notice applies, and why not.
local release, why
local branch = branchState()
if branch ~= "x86-64" then
    why = branch
else
    release, why = record, recordWhy
    if release and compare(version(release.version), THRESHOLD) < 0 then
        why = "the record names " .. release.version .. ", before " .. FIRST_DEFAULT_BRANCH_LOADER
        release = nil
    end
end
local installed = release and running or nil
local ready = runsThere(installed)
local hidden = false
local previewing = false -- nativeloader_branch_notice_preview: shown in this start whatever the record says

-- A translation that string.format refuses (a stray "%") falls back to the English text, said once in the console.
local formatFailed = false
local function format(text, code, ...)
    local ok, result = pcall(string.format, L(text, code), ...)
    if ok then return result end
    if not formatFailed then
        formatFailed = true
        MsgN("[nativeloader] branch notice: the " .. code .. " translation cannot be formatted (" .. tostring(result) .. "); English is shown")
    end
    return string.format(text, ...)
end

-- What the page shows, in the player's language. Plain strings and lists only: the page builds it with textContent.
local function content(code)
    local steps = {}
    if not ready then steps[#steps + 1] = L(TEXT.download, code) end
    steps[#steps + 1] = L(TEXT.branch, code)
    steps[#steps + 1] = L(TEXT.start, code)
    local buttons = {}
    if not ready then
        buttons[#buttons + 1] = { id = "release", label = L(TEXT.release, code), primary = true }
        if mirror() then buttons[#buttons + 1] = { id = "mirror", label = L(TEXT.mirror, code), primary = false } end
    end
    return {
        off = hidden,
        title = L(TEXT.title, code),
        intro = L(TEXT.intro, code),
        steps = steps,
        ready = ready and format(TEXT.ready, code, installed) or "",
        keeps = L(TEXT.keeps, code),
        buttons = buttons,
        hide = L(TEXT.hide, code),
    }
end

-- The page's half (plain ES5: CEF and Awesomium). It keeps one box in the main menu's right-hand column, on the home page
-- only and not over a game: directly under the game's warning (.news_disclaimer) when the page shows it, else at the
-- end of the game's news column (.news), else at a fixed place on the right where that column would be. It never
-- changes the game's own elements; it moves the loader's diagnostics panel to the left of the box when they would meet.
-- Buttons ask the menu Lua by name; the page never gives Lua an address.
local PAGE = [[
(function (config) {
  var self = window.NativeLoaderBranchNotice;
  if (self) { self.set(config); return; }
  if (!window.document || typeof document.createElement !== 'function' || typeof window.setInterval !== 'function') return;
  self = window.NativeLoaderBranchNotice = {};
  var current = null, box = null, built = '', moved = null;
  function home() {
    var hash = window.location && window.location.hash;
    return !hash || hash === '#' || hash === '#/';
  }
  function inGame() { return !!(window.gScope && window.gScope.InGame); }
  function shown(el) { return !!(el && el.offsetParent !== null && el.offsetHeight > 0); }
  function restore() {
    if (moved) { moved.el.style.right = moved.right; moved = null; }
  }
  function remove() {
    if (box && box.parentNode) box.parentNode.removeChild(box);
    restore();
  }
  function ask(id) {
    try {
      if (window.lua && typeof window.lua.Run === 'function')
        window.lua.Run('if NativeLoaderBranchNotice then NativeLoaderBranchNotice.Open(%s) end', id);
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
    box.id = 'native-loader-branch-notice';
    var s = box.style;
    s.display = 'block'; s.boxSizing = 'border-box'; s.textAlign = 'left'; s.color = '#111';
    s.background = 'rgb(236, 244, 255)'; s.border = '2px solid #2a7fd4'; s.borderRadius = '8px';
    s.padding = '10px'; s.lineHeight = '1.4'; s.cursor = 'default'; s.zIndex = '41';
    var title = node('div', box, c.title);
    title.style.fontWeight = 'bold'; title.style.color = '#0b4f96'; title.style.marginBottom = '6px';
    node('div', box, c.intro);
    // The buttons and Hide come right after the introduction, so they are in view on a short window too.
    var actions = node('div', box);
    actions.style.marginTop = '2px';
    for (var j = 0; j < c.buttons.length; j++) {
      (function (item) {
        var b = document.createElement('button');
        b.type = 'button'; b.textContent = item.label;
        b.setAttribute('data-id', item.id);
        var t = b.style;
        t.font = 'inherit'; t.fontWeight = 'bold'; t.cursor = 'pointer'; t.margin = '6px 8px 0 0';
        t.padding = '4px 10px'; t.borderRadius = '4px'; t.color = '#fff';
        t.border = '1px solid ' + (item.primary ? '#0b4f96' : '#3d4652');
        t.background = item.primary ? '#2a7fd4' : '#5b6573';
        b.onclick = function () { ask(item.id); };
        actions.appendChild(b);
      })(c.buttons[j]);
    }
    var hide = node('a', box, c.hide);
    hide.setAttribute('data-id', 'hide');
    hide.style.marginTop = '4px'; hide.style.color = '#4a5563'; hide.style.textDecoration = 'underline';
    hide.style.cursor = 'pointer'; hide.style.fontSize = '90%';
    // Hidden stays hidden on this page whatever the menu Lua sends before it has heard of the click.
    hide.onclick = function () { ask('hide'); self.hidden = true; remove(); };
    for (var i = 0; i < c.steps.length; i++) {
      var step = node('div', box, (i + 1) + '. ' + c.steps[i]);
      step.style.margin = '4px 0 0 12px';
    }
    if (c.ready) node('div', box, c.ready).style.marginTop = '6px';
    node('div', box, c.keeps).style.marginTop = '6px';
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
  function apart() {
    restore();
    var panel = document.getElementById('native-loader-diagnostics');
    if (!panel || panel.style.display === 'none') return;
    var a = box.getBoundingClientRect(), b = panel.getBoundingClientRect();
    if (a.right <= b.left || b.right <= a.left || a.bottom <= b.top || b.bottom <= a.top) return;
    var right = Number(window.innerWidth) - a.left + 12;
    if (right + panel.offsetWidth > Number(window.innerWidth) - 8) return; // no room: the box stays on top (z-index)
    moved = { el: panel, right: panel.style.right };
    panel.style.right = right + 'px';
  }
  function place() {
    if (!current || current.off || self.hidden || !home() || inGame() || !document.body) { remove(); return; }
    var signature = JSON.stringify(current);
    if (!box || built !== signature) { remove(); build(); built = signature; }
    var anchor = document.querySelector('.news_disclaimer'), news = document.querySelector('.news'), where;
    if (shown(anchor)) {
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
    apart();
  }
  self.set = function (value) { if (value && typeof value === 'object') current = value; self.place(); };
  self.place = function () { try { place(); } catch (e) { try { remove(); } catch (f) { } } };
  window.setInterval(self.place, 500);
  self.set(config);
})]]

local function json(value) return util.TableToJSON(value) end

local TIMER = "NativeLoaderBranchNotice"
-- `script`: the page's script as last built, `language`: for which language. Fields, not locals: install sets them while
-- this file loads and again later, and such a store into a local can lose its value (a defect of the game's LuaJIT).
local built = {}
local failed = false -- a build that raised, said once

-- Every two seconds while the notice is wanted: nothing while a game runs or the page loads; the page's script (built
-- again only when the language changed) is handed to the page, which installs it once per page and takes the text.
local function install()
    if hidden or (isfunction(IsInGame) and IsInGame()) then return end
    if not IsValid(pnlMainMenu) or not isfunction(pnlMainMenu.Call) then return end
    -- While the page loads, JavaScript queued for it piles up in the panel (DHTML:QueueJavascript): wait for it.
    local html = pnlMainMenu.HTML
    if IsValid(html) and isfunction(html.IsLoading) and html:IsLoading() then return end
    local code = language()
    if code ~= built.language then
        local ok, texts = pcall(content, code)
        if not ok then
            if not failed then
                failed = true
                MsgN("[nativeloader] branch notice failed: " .. tostring(texts))
            end
            return
        end
        built.language, built.script = code, PAGE .. "(" .. json(texts) .. ")"
    end
    pnlMainMenu:Call(built.script)
end

local function active() return release ~= nil or previewing end

NativeLoaderBranchNotice = {}
function NativeLoaderBranchNotice.Status() return active(), why, release and release.version, installed end
-- What the page's buttons ask for, by name: the addresses are this script's own, each checked to be exactly that.
function NativeLoaderBranchNotice.Open(which)
    if not active() then return end
    if which == "hide" then
        -- Remembered here at once; the periodic work stops, and the page is told in case its own click did not get there.
        hidden = true
        if timer and isfunction(timer.Remove) then timer.Remove(TIMER) end
        if IsValid(pnlMainMenu) and isfunction(pnlMainMenu.Call) then
            pnlMainMenu:Call("if (window.NativeLoaderBranchNotice) { window.NativeLoaderBranchNotice.hidden = true; window.NativeLoaderBranchNotice.place(); }")
        end
        return
    end
    if ready then return end -- no download buttons: the installed loader already runs there
    local url
    if which == "release" then
        url = LATEST_URL
    elseif which == "mirror" then
        url = mirror()
    end
    if url ~= LATEST_URL and (url == nil or url ~= mirror()) then return end
    MsgN("[nativeloader] branch notice: opening " .. url)
    -- gui.OpenURL: Steam's overlay browser, or GMod's prompt before it opens the system browser (lua/menu/openurl.lua).
    if istable(gui) and isfunction(gui.OpenURL) then pcall(gui.OpenURL, url) end
end

-- The page can reload (a language change, a menu update): the page's half is installed again, once per page, and is
-- given the text every two seconds (a language chosen meanwhile) until the player hides it.
local function start()
    install()
    timer.Create(TIMER, 2, 0, install)
end

if concommand and concommand.Add then
    concommand.Add("nativeloader_branch_notice_status", function()
        MsgN(string.format("[nativeloader] branch notice: %s; branch %s; record %s; first loader for the default version %s; installed loader %s; Baidu link %s; reminder %s",
            active() and (hidden and "hidden until the next start" or previewing and "shown (preview)" or "shown") or
                ("not shown (" .. tostring(why) .. ")"),
            tostring(rawget(_G, "BRANCH")), release and release.version or "-", FIRST_DEFAULT_BRANCH_LOADER,
            tostring(installed), mirror() and "set" or "none", reminder))
    end, nil, "Print whether the notice for the x86-64 beta is shown, and why")
    -- For screenshots and tests before the release: shows the notice in this start whatever the record says. Still only
    -- in the x86-64 beta's own game; the buttons open the same addresses as ever.
    concommand.Add("nativeloader_branch_notice_preview", function()
        if active() or branch ~= "x86-64" then
            MsgN("[nativeloader] branch notice preview: " .. (active() and "already shown" or "not the x86-64 beta's game (" .. tostring(branch) .. ")"))
            return
        end
        previewing = true
        installed = installedLoader()
        ready = runsThere(installed)
        MsgN("[nativeloader] branch notice preview: shown for this start")
        start()
    end, nil, "Show the notice for the x86-64 beta in this start, whatever the release record says (for screenshots)")
end

if release then start() end
