-- The renderer of the next map, the sample count and the diagnostics panel's close button: what only the menu realm can
-- reach. Hiding either panel is confined to this process, including across HTML reloads.
if not MENU_DLL or NativeLoaderMapRenderer then return end

-- told: what the page was last given, how often the sample count was asked for, and the lights a model had before a visit
-- to Source. Fields, not locals (LuaJIT issue 1085).
local menu, hidden, told = {}, {}, {}
NativeLoaderMapRenderer = menu
-- The engine guard's functions, each of which an older package or an unknown build of the game can lack.
local function native(name)
    local call = istable(nlengineguard) and nlengineguard[name]
    return isfunction(call) and call or nil
end
local function home()
    return not IsInGame() and not IsInLoading() and IsValid(pnlMainMenu) and pnlMainMenu.Call
end

---------------------------------------------------------------- the sample count

-- Source's upscalers and frame generators need one sample a pixel, and a traced picture gains nothing from more. GMod
-- refuses mat_antialias and mat_aaquality to client Lua but not here. The requested Source profile must count before its
-- first successful submission. Only mat_savechanges writes the player's saved video setting.
local ATTEMPTS = 3
-- Bit 8 reports the effective request. Retain the four submission bits for earlier runtimes.
local ACTIVE, REQUESTED, SOURCE, SINGLE_SAMPLE = 1, 32, 32 + 64, 256 + 2 + 4 + 8 + 16
local function singleSamples()
    local read, choice = native("RasterReadV1"), native("LaunchRTXV1")
    local status = read and read()
    if isnumber(status) then return bit.band(status, SOURCE) == 0 or bit.band(status, SINGLE_SAMPLE) ~= 0 end
    return choice ~= nil and choice() == true
end
local function samples()
    local count, grade = GetConVarNumber("mat_antialias"), GetConVarNumber("mat_aaquality")
    if count <= 1 and grade == 0 then told.attempts = nil return end
    -- A new sample count builds the picture's buffers again, which nobody wants in the middle of a load.
    if IsInLoading() then return end
    if not singleSamples() then told.attempts = nil return end
    if count ~= told.count or grade ~= told.grade then
        told.count, told.grade, told.attempts = count, grade, nil
    end
    told.attempts = (told.attempts or 0) + 1
    if told.attempts > ATTEMPTS + 1 then return end
    if told.attempts > ATTEMPTS then
        MsgN("[nativeloader] renderer: the game does not let the menu turn MSAA off; turn it off in the video options")
        return
    end
    if told.attempts == 1 then
        MsgN(string.format("[nativeloader] renderer: MSAA off for this session (mat_antialias %d, mat_aaquality %d)", count, grade))
    end
    if grade ~= 0 then pcall(RunConsoleCommand, "mat_aaquality", "0") end
    if count > 1 then pcall(RunConsoleCommand, "mat_antialias", "0") end
end

-- Source lights a model with up to four of the map's lights (r_worldlights). Two are enough for the fixed shaders of a
-- traced picture, so a session may start with fewer. The engine guard sets four in the reload that brings Source, and
-- the session's own number in the next. Where it could not, they come from here: GMod refuses this name to client Lua as
-- well. Asked for once a visit.
local LIGHTS = 4
local function lights()
    local count = GetConVarNumber("r_worldlights")
    if count >= LIGHTS and not told.lights then return end
    local read, shaders = native("RasterReadV1"), native("SourceShadersV1")
    local status = read and read()
    if not isnumber(status) then return end
    local source = bit.band(status, ACTIVE + REQUESTED) == ACTIVE + REQUESTED
    -- The guard changes the number together with the materials, and Source's picture stays for a moment after that.
    if shaders then source = shaders() == true end
    if source then
        if told.lights then return end
        told.lights = count
        pcall(RunConsoleCommand, "r_worldlights", tostring(LIGHTS))
    elseif told.lights then
        if count == LIGHTS then pcall(RunConsoleCommand, "r_worldlights", tostring(told.lights)) end
        told.lights = nil
    end
end

---------------------------------------------------------------- the home page

-- The HTML page uses fixed calls with booleans only. Neither selection invokes a map command. Start New Game and the
-- other menu routes work as usual. The page has no timer of its own: this script has it placed again once a second
-- while the home page is open, and nothing of it runs in a game.
local PAGE = [=[
(function () {
  if (!document.body || window.NativeLoaderMapSettings) return;
  function node(tag, parent, name) {
    var el = document.createElement(tag);
    el.className = name;
    parent.appendChild(el);
    return el;
  }
  var style = node('style', document.head, '');
  style.textContent =
    '#native-loader-diagnostics.nl-closed{display:none!important}' +
    '#native-loader-diagnostics strong{padding-right:26px}' +
    '#native-loader-diagnostics .nl-hide,#nl-renderer .nl-hide{position:absolute;top:5px;right:6px;width:28px;height:28px;margin:0;padding:0;border:0;border-radius:4px;background:transparent;color:#c6d3e3;font:21px/27px Arial,sans-serif;cursor:pointer}' +
    '#native-loader-diagnostics .nl-hide:hover,#nl-renderer .nl-hide:hover{color:white;background:#445568}' +
    '#nl-renderer{position:fixed;box-sizing:border-box;z-index:40;right:18px;bottom:82px;width:430px;max-width:42vw;padding:13px 15px 14px;background:rgba(16,23,32,.94);border:1px solid #518fc8;border-radius:6px;color:#fff;font:14px/1.4 Arial,sans-serif}' +
    '#nl-renderer.nl-restart{border-color:#d8a44e}' +
    '#nl-renderer .nl-title{font-size:16px;font-weight:bold;padding-right:23px}' +
    '#nl-renderer .nl-modes{display:flex;background:#101820;border:1px solid #435870;border-radius:5px;padding:3px;margin:10px 0 9px}' +
    '#nl-renderer.nl-restart .nl-modes{display:none}' +
    '#nl-renderer.nl-restart .nl-note{margin-top:8px;font-size:14px}' +
    '#nl-renderer .nl-mode{flex:1;margin:0;padding:8px 3px;min-width:0;cursor:pointer;font:bold 14px Arial,sans-serif;color:#c3d2e1;border:0;background:transparent;border-radius:3px}' +
    '#nl-renderer .nl-mode:hover{background:#263b52;color:#fff}' +
    '#nl-renderer .nl-mode[aria-pressed=true]{background:#126ac2;color:#fff}' +
    '#nl-renderer .nl-note{color:#c2d1e0;font-size:13px}' +
    '@media(min-width:2500px){#nl-renderer{padding:16px 18px}#nl-renderer .nl-mode,#nl-renderer .nl-note{font-size:16px}#nl-renderer .nl-title{font-size:19px}}';
  var panel = node('section', document.body, '');
  panel.id = 'nl-renderer';
  panel.style.display = 'none';
  function button(parent, name, call) {
    var item = node('button', parent, name);
    item.type = 'button';
    item.onclick = function (ev) {
      ev.preventDefault();
      ev.stopPropagation();
      if (window.lua && window.lua.Run) window.lua.Run(call);
    };
    return item;
  }
  var title = node('div', panel, 'nl-title');
  var close = button(panel, 'nl-hide', 'NativeLoaderMapRenderer.Hide(false)');
  close.textContent = '×';
  var modes = node('div', panel, 'nl-modes');
  var rtx = button(modes, 'nl-mode', 'NativeLoaderMapRenderer.Choose(true)');
  var source = button(modes, 'nl-mode', 'NativeLoaderMapRenderer.Choose(false)');
  var note = node('div', panel, 'nl-note');
  rtx.textContent = 'RTX Remix';
  function label(item, text) {
    item.title = text;
    item.setAttribute('aria-label', text);
  }
  function shown(el) {
    var box = el && el.offsetHeight > 0 ? el.getBoundingClientRect() : null;
    return box && box.right > box.left ? box : null;
  }
  var data;
  // Beside or above the diagnostics, wherever neither they nor the news, the notices in the news column and the
  // menu's own links are in the way. Narrower on a small screen. Without such a place it covers the news, and only then
  // a notice.
  function fit(debug) {
    var W = window.innerWidth, H = window.innerHeight, taken = [], widths = ['', '330px', '270px'];
    var spots = [debug ? [Math.max(18, W - debug.right), H - debug.top + 10] : [18, 82]];
    function add(box, beside) {
      if (!box) return;
      taken.push(box);
      if (!beside) return;
      spots.push([W - box.left + 10, 82]);
      if (debug) spots.push([W - box.left + 10, H - debug.top + 10]);
    }
    add(shown(document.querySelector('.options ul')), false);
    add(debug, true);
    add(shown(document.getElementById('native-loader-update-notice')), true);
    add(shown(document.getElementById('native-loader-branch-notice')), true);
    var news = shown(document.querySelector('.news_item'));
    function free(boxes, spot, wide, tall) {
      var right = W - spot[0], bottom = H - spot[1], left = right - wide, top = bottom - tall;
      if (left < 8 || top < 8) return false;
      for (var i = 0; i < boxes.length; i++) {
        var box = boxes[i];
        if (left < box.right + 6 && right > box.left - 6 && top < box.bottom + 6 && bottom > box.top - 6) return false;
      }
      return true;
    }
    function search(boxes, layer) {
      for (var w = 0; w < widths.length; w++) {
        panel.style.width = widths[w];
        for (var s = 0; s < spots.length; s++)
          if (free(boxes, spots[s], panel.offsetWidth, panel.offsetHeight)) return { spot: spots[s], layer: layer };
      }
      panel.style.width = '';
      return null;
    }
    var found = search(news ? taken.concat(news) : taken, '');
    if (!found && news) spots.push([W - news.right + 8, H - news.bottom + 8]);
    return found || search(taken, '43') || { spot: spots[0], layer: '43' };
  }
  function place() {
    if (!data) return;
    var hash = window.location.hash;
    var home = window.gScope && !window.gScope.InGame && (!hash || hash === '#/' || hash === '#');
    var debug = document.getElementById('native-loader-diagnostics');
    if (debug) {
      if (!debug.nlClose) {
        debug.nlClose = button(debug, 'nl-hide', 'NativeLoaderMapRenderer.Hide(true)');
        debug.nlClose.textContent = '×';
      }
      label(debug.nlClose, data.hide);
      if (data.debugHidden) debug.classList.add('nl-closed');
    }
    if (!home || data.hidden || !(data.available || data.restart)) { panel.style.display = 'none'; return; }
    panel.style.display = 'block';
    var at = fit(data.debugHidden ? null : shown(debug));
    panel.style.right = at.spot[0] + 'px';
    panel.style.bottom = at.spot[1] + 'px';
    panel.style.zIndex = at.layer;
  }
  window.NativeLoaderMapSettings = {
    set: function (state) {
      data = state;
      panel.className = state.restart ? 'nl-restart' : '';
      title.textContent = state.title;
      source.textContent = state.source;
      note.textContent = state.note;
      label(close, state.hide);
      rtx.setAttribute('aria-pressed', String(!!state.rtx));
      source.setAttribute('aria-pressed', String(!state.rtx));
      place();
    },
    place: place,
    leave: function () { panel.style.display = 'none'; }
  };
  window.addEventListener('hashchange', place);
  window.addEventListener('resize', place);
})();
]=]

local function refresh(force)
    if not home() then
        -- The page stays loaded and is the pause menu of a game.
        if told.panel and IsValid(told.panel) then
            told.panel:Call("if (window.NativeLoaderMapSettings) window.NativeLoaderMapSettings.leave()")
        end
        told.panel = nil
        return
    end
    local html = pnlMainMenu.HTML
    if IsValid(html) and isfunction(html.IsLoading) and html:IsLoading() then told.panel = nil return end
    local choice, about = native("LaunchRTXV1"), native("SourceStateV1")
    local rtx = choice and choice()
    -- "switchable", "fixed" (this start has no Source shaders) or "refused": the game was updated and the shaders that
    -- RTX needs could not be put in place. The guard has noted it for the next start, which then works without them.
    local state = about and about()
    local restart = state == "refused"
    local L = NativeLoaderLoadStatus and NativeLoaderLoadStatus.Translate or function(s) return s end
    local page = util.TableToJSON({
        available = isbool(rtx) and (state == nil or state == "switchable"), restart = restart,
        rtx = rtx == true, hidden = hidden.renderer == true, debugHidden = hidden.debug == true,
        title = restart and L("RTX Remix needs one restart") or L("Map renderer"), source = L("Vanilla (Source)"),
        hide = L("Hide until the next launch"),
        note = restart and L("Garry's Mod was updated, and the picture is not path traced yet. Quit the game and start it once more.")
            or L("Switch in game from Q > RTX Remix. Upscaling and frame generation work in both modes."),
    })
    if force or told.panel ~= pnlMainMenu or told.page ~= page then
        pnlMainMenu:Call(PAGE .. "if (window.NativeLoaderMapSettings) window.NativeLoaderMapSettings.set(" .. page .. ")")
        told.panel, told.page = pnlMainMenu, page
    else
        pnlMainMenu:Call("if (window.NativeLoaderMapSettings) window.NativeLoaderMapSettings.place(); else if (window.lua) window.lua.Run('NativeLoaderMapRenderer.Install()')")
    end
end
function menu.Install() refresh(true) end
function menu.Choose(rtx)
    local choice, about = native("LaunchRTXV1"), native("SourceStateV1")
    if not home() or not isbool(rtx) or not choice then return end
    local state = about and about()
    if state ~= nil and state ~= "switchable" then return end
    choice(rtx)
    samples() -- before a map can start
    refresh(true)
end
function menu.Hide(debug)
    if not home() or not isbool(debug) then return end
    hidden[debug and "debug" or "renderer"] = true
    refresh(true)
end
samples()
timer.Create("NativeLoaderMapRenderer", 1, 0, function()
    samples()
    lights()
    refresh()
end)
