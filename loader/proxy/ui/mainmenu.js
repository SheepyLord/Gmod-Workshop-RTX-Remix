// Main-menu diagnostics. Data is text-only; nothing is uploaded or opened automatically.
(function () {
  'use strict';
  // The verified RTX multiplayer bootstrap starts here. It needs only the menu's Lua bridge, not the
  // diagnostics panel or the menu controller it decorates, so a changed menu cannot stop it.
  if (!window.NativeLoaderClientBootstrap || window.NativeLoaderClientBootstrapRequested) return;
  var attempts = 0;
  function request() {
    if (window.NativeLoaderClientBootstrapRequested) return;
    if (window.lua && window.lua.Run) {
      window.NativeLoaderClientBootstrapRequested = true;
      window.lua.Run('require( "nlrtxclient" )');
    } else if (++attempts < 240 && window.setTimeout) {
      window.setTimeout(request, 500);
    }
  }
  request();
})();

// The loader update reminder uses the stock menu Lua bridge.
(function () {
  'use strict';
  var data = window.NativeLoaderDiagnostics, catalogs = window.NativeLoaderDiagnosticLabels;
  if (!data || !data.rtx_active || !catalogs || window.NativeLoaderMenuNoticesInstalled) return;
  window.NativeLoaderMenuNoticesInstalled = true;
  var state, modal, location, shown = false;
  var requested = false, attempts = 0;
  function decimal(a, b) { return a.length !== b.length ? a.length - b.length : a < b ? -1 : a > b ? 1 : 0; }
  function version(value) {
    if (typeof value !== 'string' || value.length > 128) return null;
    var match = /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$/.exec(value);
    if (!match || match[0].length !== value.length) return null;
    var core = match.slice(1, 4), pre = match[4] ? match[4].split('.') : [];
    if (core.some(function (n) { return decimal(n, '18446744073709551615') > 0; }) ||
        pre.some(function (n) { return /^[0-9]+$/.test(n) && n.length > 1 && n[0] === '0'; })) return null;
    return {core: core, pre: pre};
  }
  function compare(a, b) {
    for (var i = 0; i < 3; i++) { var c = decimal(a.core[i], b.core[i]); if (c) return c; }
    if (!a.pre.length || !b.pre.length) return a.pre.length ? -1 : b.pre.length ? 1 : 0;
    for (var j = 0; j < Math.min(a.pre.length, b.pre.length); j++) {
      var x = a.pre[j], y = b.pre[j], xn = /^[0-9]+$/.test(x), yn = /^[0-9]+$/.test(y);
      var order = xn && yn ? decimal(x, y) : xn !== yn ? (xn ? -1 : 1) : x < y ? -1 : x > y ? 1 : 0;
      if (order) return order;
    }
    return a.pre.length - b.pre.length;
  }
  var release = data.released_loader, current = version(data.loader && data.loader.version);
  if (!release || Object.keys(release).sort().join(',') !== 'url,version' || !version(release.version) ||
      release.url !== 'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v' + release.version ||
      !current || compare(version(release.version), current) <= 0) release = null;
  // ADR 0323: an update the RTX package delivered, already checked by the loader: the reminder shows at once,
  // with Review update; it reviews the delivered files without the network.
  var delivered = data.loader_update;
  if (!delivered || delivered.source !== 'package' || !version(delivered.version) || !current ||
      compare(version(delivered.version), current) <= 0) delivered = null;
  // The reminder never shows one version and reviews another (M8): with a delivered update it names that one.
  if (delivered)
    release = {version: delivered.version, url: 'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v' + delivered.version};
  function labels() {
    var code = String(typeof gScope !== 'undefined' && gScope && gScope.Language || 'en').toLowerCase();
    return catalogs[code === 'zh' || code === 'zh-cn' ? 'zh-CN' : code === 'zh-tw' ? 'zh-TW' : code] || catalogs.en;
  }
  function run() {
    if (!window.lua || typeof window.lua.Run !== 'function') throw Error('menu bridge unavailable');
    return window.lua.Run.apply(window.lua, arguments);
  }
  function close() { if (modal && modal.parentNode) modal.parentNode.removeChild(modal); modal = null; }
  function node(tag, parent, text) {
    var child = document.createElement(tag); if (text) child.textContent = text; parent.appendChild(child); return child;
  }
  function dialog(title) {
    close();
    modal = node('div', document.body); modal.id = 'native-loader-modal';
    // The stock Awesomium menu does not support CSS clamp(), inset or modern flex layout.
    modal.style.fontSize = Math.max(16, Math.min(36, (Number(window.innerHeight) || 900) * 0.0165)) + 'px';
    var card = node('section', modal); card.setAttribute('role', 'dialog'); card.setAttribute('aria-modal', 'true');
    var heading = node('h2', card, title); heading.id = 'native-loader-modal-title';
    card.setAttribute('aria-labelledby', heading.id);
    return card;
  }
  function button(parent, text, action) {
    var item = node('button', parent, text); item.type = 'button'; item.onclick = action; return item;
  }
  function reminder() {
    if (!release || !state || shown || state.update_seen || state.ignored_version === release.version || modal) return;
    var scope = typeof gScope !== 'undefined' ? gScope : null;
    if (!scope || scope.InGame || location && location.path() !== '/' ||
        !location && window.location.hash && window.location.hash !== '#/' && window.location.hash !== '#') return;
    try {
      var l = labels(), card = dialog(l.update_title);
      node('p', card, l.update_versions.replace('{current}', data.loader.version).replace('{latest}', release.version));
      node('p', card, l.update_instructions);
      var actions = node('div', card);
      button(actions, l.update_open, function () { try { run('gui.OpenURL( %s )', release.url); } catch (_) { } close(); });
      if (window.NativeLoaderCanReview && delivered) button(actions, l.update_review, function () {
        run('if NativeLoaderRTXClient and NativeLoaderRTXClient.ReviewUpdate then NativeLoaderRTXClient.ReviewUpdate() end');
        close();
      });
      button(actions, l.update_later, close).focus();
      button(actions, l.update_ignore.replace('{version}', release.version), function () {
        try { run('cookie.Set("nativeloader.loader-update-ignored", %s)', release.version); } catch (_) { }
        close();
      });
      shown = true;
      run('_G.NativeLoaderUpdateSession = %s', data.session_token);
    } catch (_) { close(); }
  }
  window.NativeLoaderReceiveMenuState = function (value) {
    if (!value || value.session_token !== data.session_token) return;
    window.NativeLoaderCanReview = value.can_review_update === true;
    state = {update_seen: value.update_seen === true, ignored_version: value.ignored_version};
    reminder();
  };
  function install() {
    if (!document.body) return;
    if (!document.getElementById('native-loader-modal-style')) {
      var style = node('style', document.head); style.id = 'native-loader-modal-style';
      style.textContent = '#native-loader-modal{position:fixed;left:0;top:0;right:0;bottom:0;z-index:10000;background:rgba(0,0,0,.76);font:16px/1.55 Arial,sans-serif;color:#edf4ff}' +
        '#native-loader-modal section{position:absolute;left:50%;top:50%;-webkit-transform:translate(-50%,-50%);transform:translate(-50%,-50%);box-sizing:border-box;width:44em;max-width:90%;max-height:90%;overflow:auto;background:#162333;border:2px solid #468ed0;border-radius:8px;padding:1.6em;box-shadow:0 8px 50px #000}' +
        '#native-loader-modal h2{font-size:1.35em;margin:0 0 .8em}#native-loader-modal p{margin:.8em 0;white-space:pre-line}' +
        '#native-loader-modal button{font:inherit;padding:.5em .8em;margin:.8em .6em 0 0;background:#264867;color:white;border:1px solid #8ab1d7;border-radius:4px;cursor:pointer}';
    }
    poll();
    if (window.setInterval) window.setInterval(poll, 500);
  }
  try {
    if (typeof App !== 'undefined' && App.run) App.run(['$location', function (loc) {
      if (loc && typeof loc.path === 'function') location = loc;
    }]);
  } catch (_) { }
  function poll() {
    if (!requested && attempts++ < 120 && window.lua && window.lua.Run && window.NativeLoaderMenuChoices && data.session_token) {
      try { run(window.NativeLoaderMenuChoices, data.session_token); requested = true; } catch (_) { }
    }
    reminder();
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', install);
  else install();
})();
(function () {
  'use strict';
  var data = window.NativeLoaderDiagnostics;
  var catalogs = window.NativeLoaderDiagnosticLabels;
  if (!data || !catalogs || window.NativeLoaderDiagnosticsInstalled) return;
  window.NativeLoaderDiagnosticsInstalled = true;
  var panel, body, copyButton, project;
  var updateLink;
  var last = '';
  var previous, commit, warningVisible = false, warningChecked = false, noticesLoaded = false, everInGame = false;
  var requestedAt = 0, noticeAttempts = 0;
  var failures = ['device_lost', 'cs_exception', 'allocation_failed', 'out_of_memory', 'likely_out_of_memory', 'crash'];
  function requestNotices() {
    if (!data.session_token || !window.NativeLoaderReadNotices || !window.lua || !window.lua.Run) return;
    if ((warningChecked || everInGame) && noticesLoaded || noticeAttempts >= 120) return;
    var now = Date.now();
    if (now - requestedAt < 1000) return;
    requestedAt = now; noticeAttempts++;
    window.lua.Run(window.NativeLoaderReadNotices, data.session_token, Number(data.process_id) || 0);
  }
  window.NativeLoaderReceiveNotices = function (value) {
    if (!value || !data.session_token || value.session_token !== data.session_token) return;
    var old = value.previous_session;
    if (old && typeof old.reason === 'string') {
      previous = {reason: old.reason, folder: typeof old.folder === 'string' ? old.folder.slice(0, 4096) : ''};
      noticesLoaded = true;
    }
    var current = value.commit;
    var age = current ? Date.now() - Date.parse(current.time_utc) : NaN;
    if (!warningChecked && !everInGame && panel && panel.style.display === 'block' && current &&
        current.session_token === data.session_token && age >= -5000 && age <= 30000 &&
        typeof current.commit_total === 'number' && isFinite(current.commit_total) && current.commit_total >= 0 &&
        typeof current.commit_limit === 'number' && isFinite(current.commit_limit) && current.commit_limit > 0 &&
        typeof current.warning === 'boolean') {
      commit = current; warningChecked = true;
      warningVisible = current.warning && value.warning_allowed === true;
      if (warningVisible && window.lua && window.lua.Run)
        window.lua.Run('_G.NativeLoaderRAMWarningSession = %s', data.session_token);
    }
    last = '';
    if (panel) update();
  };
  function language(scope) {
    var code = String(scope && scope.Language || 'en').toLowerCase();
    if (code === 'zh' || code === 'zh-cn') code = 'zh-CN';
    if (code === 'zh-tw') code = 'zh-TW';
    return catalogs[code] || catalogs.en;
  }
  function gib(value) { return (Number(value) / 1073741824).toFixed(1) + ' GiB'; }
  function hash(value, labels) { return value ? value.slice(0, 12) : labels.unavailable; }
  function element(tag, parent) {
    var item = document.createElement(tag); parent.appendChild(item); return item;
  }
  function update() {
    var scope = typeof gScope !== 'undefined' ? gScope : null;
    var labels = language(scope);
    if (updateLink) {
      updateLink.textContent = labels.update_check;
      updateLink.style.display = window.NativeLoaderCanReview && !document.getElementById('native-loader-modal') ? '' : 'none';
    }
    var home = !window.location || !window.location.hash || window.location.hash === '#/' || window.location.hash === '#';
    if (scope && scope.InGame) everInGame = true;
    panel.style.display = scope && !scope.InGame && home ? 'block' : 'none';
    if (panel.style.display === 'none') { warningVisible = false; return; }
    requestNotices();
    var game = scope.Version && String(scope.Version) !== '0' ? String(scope.Version) : labels.unavailable;
    // GMod's BRANCH is "unknown" on its default branch (its own menu names a branch only when it is not): the
    // diagnostics call that branch "main", as players and Facepunch do.
    var branch = scope.Branch ? String(scope.Branch) : '';
    if (branch === 'unknown') branch = 'main';
    if (branch) game += ' · ' + branch;
    var signature = JSON.stringify([labels, game, previous, warningVisible, commit]);
    if (signature === last) return;
    last = signature;
    while (body.firstChild) body.removeChild(body.firstChild);
    var title = element('strong', body); title.textContent = labels.heading;
    var lines = [labels.heading];
    var accountLabels = {disabled: 'account_disabled', 'not listed': 'account_not_listed', unknown: 'account_unknown'};
    if (!data.rtx_active && Object.prototype.hasOwnProperty.call(accountLabels, data.workshop_account_notice)) {
      var accountLine = element('div', body);
      accountLine.className = 'nl-debug-warning';
      accountLine.textContent = labels[accountLabels[data.workshop_account_notice]];
      lines.push(accountLine.textContent);
    }
    function notice(label, text) {
      var line = element('div', body); line.className = 'nl-debug-warning'; line.textContent = label + ': ' + text;
      lines.push(label + ': ' + text);
    }
    if (previous && failures.indexOf(previous.reason) !== -1)
      notice(labels.previous_session, labels['failure_' + previous.reason] + ' · ' + (previous.folder || labels.evidence_unavailable));
    if (warningVisible)
      notice(labels.ram_warning_heading, gib(commit.commit_total) + ' / ' + gib(commit.commit_limit) + '. ' + labels.ram_warning);
    function row(label, value, full) {
      var line = element('div', body);
      var key = element('span', line); key.className = 'nl-debug-key'; key.textContent = label + ': ';
      var text = element('span', line); text.textContent = value;
      if (full) text.title = 'SHA-256: ' + full;
      lines.push(label + ': ' + value + (full ? '\nSHA-256: ' + full : ''));
    }
    row(labels.os, data.os || labels.unavailable);
    row(labels.cpu, (data.cpu || labels.unavailable) + (data.threads ? ' · ' + data.threads + ' ' + labels.threads : ''));
    row(labels.ram, data.memory ? gib(data.memory) : labels.unavailable);
    if (!data.graphics.length) row(labels.gpu, labels.unavailable);
    data.graphics.forEach(function (gpu) { row(labels.gpu, gpu.name + (gpu.memory ? ' · ' + gib(gpu.memory) : '')); });
    if (data.performance_tier && data.performance_tier.adapter && data.performance_tier.layer) {
      var tier = data.performance_tier;
      row(labels.performance_tier, labels['tier_' + tier.tier] + ' · ' + labels['tier_' + tier.source]);
    }
    row(labels.game, game);
    row(labels.loader, data.loader.version + ' · ' + hash(data.loader.sha256, labels), data.loader.sha256);
    var contentCount = 0;
    data.packages.forEach(function (item) {
      if (item.id === 'gmod-rtx-remix')
        row(labels.package + ' (' + item.id + ')', item.version + ' · ' + hash(item.sha256, labels), item.sha256);
      else contentCount++;
    });
    row(labels.content_addons, labels.content_enabled.replace('{count}', String(contentCount)));
    copyButton.textContent = labels.copy;
    copyButton.onclick = function () {
      if (window.lua && window.lua.Run) window.lua.Run('SetClipboardText( %s )', lines.join('\n'));
    };
    project.textContent = labels.project;
  }
  function install() {
    if (!document.body || document.getElementById('native-loader-diagnostics')) return;
    var style = element('style', document.head);
    style.textContent = '#native-loader-diagnostics{position:fixed;right:18px;bottom:82px;width:430px;max-width:42vw;max-height:42vh;overflow:auto;box-sizing:border-box;padding:12px 14px;background:rgba(16,23,32,.88);border:1px solid #2387ed;border-radius:5px;color:#eee;font:12px/1.55 Arial,sans-serif;z-index:40;user-select:text}#native-loader-diagnostics strong{display:block;color:#a9d4ff;margin-bottom:5px}#native-loader-diagnostics .nl-debug-key{color:#aab9cc}#native-loader-diagnostics button{margin-top:8px;padding:3px 8px;border:1px solid #60738d;background:#24364d;color:#fff;cursor:pointer}#native-loader-diagnostics a{margin-left:12px;color:#83bbff;cursor:pointer}';
    style.textContent += '#native-loader-diagnostics .nl-debug-warning{color:#ffd58d;border-left:2px solid #d8a44e;padding-left:8px;margin:7px 0;overflow-wrap:anywhere}';
    panel = element('section', document.body); panel.id = 'native-loader-diagnostics'; panel.style.display = 'none';
    body = element('div', panel);
    copyButton = element('button', panel); copyButton.type = 'button';
    project = element('a', panel); project.href = '#';
    updateLink = element('a', panel); updateLink.href = '#'; updateLink.style.display = 'none';
    updateLink.onclick = function (event) {
      event.preventDefault();
      // The explicit check: the package's offer and GitHub's release (ADR 0323); a client without it reviews.
      if (window.NativeLoaderCanReview && window.lua && window.lua.Run)
        window.lua.Run('if NativeLoaderRTXClient and NativeLoaderRTXClient.CheckUpdate then NativeLoaderRTXClient.CheckUpdate() ' +
                       'elseif NativeLoaderRTXClient and NativeLoaderRTXClient.ReviewUpdate then NativeLoaderRTXClient.ReviewUpdate() end');
    };
    project.onclick = function (event) {
      event.preventDefault();
      if (window.lua && window.lua.Run) window.lua.Run('gui.OpenURL( %s )', 'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix');
    };
    update(); window.setInterval(update, 500);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', install);
  else install();
})();
