// Runs the page's half of the companion's notice for the x86-64 beta (the PAGE string of
// companion/nativeloader/lua/nativeloader/menu/branch_notice.lua, ADR 0322) against a mocked main-menu page: the game's
// right-hand column (.news with its news card and, on the x86-64 build of 2026-12-02, the warning .news_disclaimer),
// the loader's diagnostics panel and the menu's Lua bridge.
// Usage: node branch_notice_page.js <branch_notice.lua>. Prints PASS lines; exits 1 on a failure.
'use strict';
const fs = require('fs');
const vm = require('vm');

const lua = fs.readFileSync(process.argv[2], 'utf8');
const start = lua.indexOf('local PAGE = [[');
const end = lua.indexOf(']]', start);
if (start < 0 || end < 0) throw new Error('PAGE not found');
const page = lua.slice(start + 'local PAGE = [['.length, end);

function check(condition, what) { if (!condition) { console.error('FAIL ' + what); process.exit(1); } }

class Element {
  constructor(tag, doc) {
    this.tagName = tag.toUpperCase(); this.doc = doc; this.children = []; this.parentNode = null;
    this.style = {}; this.attributes = {}; this.className = ''; this.id = ''; this._text = '';
    this.layout = { width: 0, height: 0, top: 0, left: 0, visible: true };
  }
  get textContent() { return this._text + this.children.map((c) => c.textContent).join(''); }
  set textContent(value) { this._text = String(value); }
  set innerHTML(value) { throw new Error('innerHTML must not be used'); }
  setAttribute(name, value) { this.attributes[name] = String(value); }
  getAttribute(name) { return this.attributes[name]; }
  appendChild(child) { if (child.parentNode) child.parentNode.removeChild(child); child.parentNode = this; this.children.push(child); return child; }
  insertBefore(child, ref) {
    if (child.parentNode) child.parentNode.removeChild(child);
    const at = ref ? this.children.indexOf(ref) : -1;
    child.parentNode = this;
    if (at < 0) this.children.push(child); else this.children.splice(at, 0, child);
    return child;
  }
  removeChild(child) { const at = this.children.indexOf(child); if (at >= 0) this.children.splice(at, 1); child.parentNode = null; return child; }
  get nextSibling() { if (!this.parentNode) return null; const s = this.parentNode.children; return s[s.indexOf(this) + 1] || null; }
  get lastChild() { return this.children[this.children.length - 1] || null; }
  attached() { let n = this; while (n) { if (n === this.doc.body) return true; n = n.parentNode; } return false; }
  // As in a browser: null when the element or any ancestor is not displayed (ng-hide is display: none).
  get offsetParent() {
    if (!this.attached()) return null;
    for (let n = this; n && n !== this.doc.body; n = n.parentNode) if (!n.layout.visible || n.style.display === 'none') return null;
    return this.doc.body;
  }
  get offsetWidth() { return this.offsetParent ? this.doc.measure(this).width : 0; }
  get offsetHeight() { return this.offsetParent ? this.doc.measure(this).height : 0; }
  getBoundingClientRect() { const m = this.doc.measure(this); return { top: m.top, left: m.left, right: m.left + m.width, bottom: m.top + m.height }; }
  all() { return [this].concat(...this.children.map((c) => c.all())); }
}

function makePage(options) {
  options = options || {};
  const runs = [], intervals = [];
  const doc = { };
  doc.body = new Element('body', doc); doc.head = new Element('head', doc);
  doc.createElement = (tag) => new Element(tag, doc);
  doc.querySelector = (selector) => {
    if (options.throwing) throw new Error('querySelector failed');
    const name = selector.replace(/^\./, '');
    return doc.body.all().find((e) => e.className === name) || null;
  };
  doc.getElementById = (id) => doc.body.all().find((e) => e.id === id) || null;
  const win = {
    document: doc, innerWidth: 1920, innerHeight: options.height || 1080,
    location: { hash: '#/' },
    lua: { Run(format, value) { runs.push(format.replace('%s', JSON.stringify(value))); } },
    setInterval(fn, ms) { intervals.push(fn); return intervals.length; },
    getComputedStyle(el) { return { fontSize: el.className === 'news_disclaimer' ? '14.4px' : '12px' }; },
    JSON,
  };
  win.window = win;
  // The game's column: x86-64 build of 2026-12-02, garrysmod/html/template/main.html and css/menu/Menu.css.
  let news = null, card = null, buttons = null, warning = null;
  if (options.news !== false) {
    news = doc.createElement('div'); news.className = 'news'; doc.body.appendChild(news);
    card = doc.createElement('div'); card.className = 'news_item'; news.appendChild(card);
    buttons = doc.createElement('div'); buttons.className = 'news_buttons'; news.appendChild(buttons);
    if (options.warning !== false) {
      warning = doc.createElement('div'); warning.className = 'news_disclaimer'; news.appendChild(warning);
      warning.layout.visible = options.warning !== 'hidden';
    }
    news.layout.visible = options.news !== 'hidden';
  }
  let diagnostics = null;
  if (options.diagnostics) {
    diagnostics = doc.createElement('section'); diagnostics.id = 'native-loader-diagnostics';
    diagnostics.style.display = 'block'; diagnostics.style.right = '';
    doc.body.appendChild(diagnostics);
  }
  // Assumed sizes, not a measurement: no fonts or text layout run here. The positions follow the x86-64 build's CSS at
  // 1920x1080 (.news at right 50px, top 75px; the card 512x256; the warning 22px below the card); the warning's 620px
  // width and 244px height and the box's 340px are estimates from its lines (body 12px, "larger", 20px lines). The
  // "fits" and "scrolls" checks are arithmetic on these numbers; only the game's own page measures them.
  doc.measure = (el) => {
    if (el === news) return { width: 620, height: 600, top: 75, left: 1920 - 50 - 620 };
    if (el === card) return { width: 512, height: 256, top: 75, left: 1920 - 50 - 512 };
    if (el === warning) return { width: 620, height: 244, top: 75 + 256 + 3 + 16 + 22, left: 1250 };
    if (el === diagnostics) {
      const right = diagnostics.style.right ? parseFloat(diagnostics.style.right) : 18;
      return { width: 430, height: 300, top: 1080 - 82 - 300, left: 1920 - right - 430 };
    }
    if (el.id === 'native-loader-branch-notice') {
      const width = parseFloat(el.style.width) || 0, height = options.boxHeight || 340;
      if (el.style.position === 'fixed') return { width, height, top: 75, left: 1920 - 50 - width };
      if (el.parentNode === news && el.attributes['data-place'] === 'below') return { width, height, top: 616 + 10, left: 1250 };
      return { width, height, top: 75 + 256 + 19 + 22, left: 1250 };
    }
    return { width: 100, height: 20, top: 0, left: 0 };
  };
  const context = vm.createContext(win);
  const install = (config) => vm.runInContext(page + '(' + JSON.stringify(config) + ')', context);
  const box = () => doc.getElementById('native-loader-branch-notice');
  const tick = () => intervals.forEach((fn) => fn());
  return { win, doc, runs, intervals, install, box, tick, news, card, buttons, warning, diagnostics };
}

const CONFIG = {
  off: false, title: "RTX Remix for Garry's Mod: moving to the Default Public Version", intro: 'Intro <b>text</b>',
  steps: ['Download step', 'Branch step', 'Start step'], ready: '', keeps: 'Keeps working',
  buttons: [{ id: 'release', label: 'Download the new loader (GitHub)', primary: true }], hide: 'Hide until the next start',
};
function copy(extra) { return Object.assign(JSON.parse(JSON.stringify(CONFIG)), extra || {}); }
function buttons(box) { return box.all().filter((e) => e.tagName === 'BUTTON'); }

{
  const p = makePage();
  const before = p.news.children.slice();
  p.install(copy());
  const box = p.box();
  check(box, 'the box is placed');
  check(box.parentNode === p.news && p.warning.nextSibling === box, 'directly below the game\'s warning');
  check(box.getAttribute('data-place') === 'below', 'placed below: ' + box.getAttribute('data-place'));
  check(box.style.width === '620px', 'as wide as the warning: ' + box.style.width);
  check(box.style.fontSize === '14.4px', 'in the warning\'s font size: ' + box.style.fontSize);
  check(p.news.children.length === before.length + 1 && before.every((e, i) => p.news.children[i] === e),
    'the game\'s own elements stay where they are');
  check(Object.keys(p.warning.style).length === 0 && Object.keys(p.card.style).length === 0, 'the game\'s elements are not restyled');
  const text = box.textContent;
  check(text.indexOf(CONFIG.title) === 0, 'the title first, naming RTX Remix for Garry\'s Mod');
  check(text.indexOf('1. Download step') > 0 && text.indexOf('2. Branch step') > 0 && text.indexOf('3. Start step') > 0, 'numbered steps');
  check(text.indexOf('Intro <b>text</b>') > 0, 'text stays text');
  const b = buttons(box);
  check(b.length === 1 && b[0].textContent === 'Download the new loader (GitHub)', 'the GitHub button');
  const order = box.all().map((e) => e.getAttribute('data-id') || e._text).filter((t) => t);
  const at = (t) => order.findIndex((x) => x === t || String(x).indexOf(t) === 0);
  check(at('Intro') < at('release') && at('release') < at('hide') && at('hide') < at('1. Download step') &&
    at('3. Start step') < at('Keeps working'), 'title, intro, then the buttons and Hide, then the steps: ' + JSON.stringify(order));
  b[0].onclick();
  check(p.runs.length === 1 && p.runs[0] === 'if NativeLoaderBranchNotice then NativeLoaderBranchNotice.Open("release") end',
    'the button asks the menu Lua by name: ' + p.runs[0]);
  check(box.style.maxHeight === '', 'fits at 1080 without scrolling');
  p.tick();
  check(p.box() === box && p.news.children.filter((e) => e === box).length === 1, 'one box, kept in place');
  console.log('PASS below-warning');
}
{
  const p = makePage({ warning: 'hidden' });
  p.install(copy());
  const box = p.box();
  check(box && box.parentNode === p.news && p.news.lastChild === box, 'at the end of the news column without the warning');
  check(box.getAttribute('data-place') === 'news', 'placed in the column: ' + box.getAttribute('data-place'));
  const q = makePage({ warning: false });
  q.install(copy());
  check(q.box().getAttribute('data-place') === 'news', 'a build without the warning: in the column');
  console.log('PASS news-column');
}
{
  for (const news of [false, 'hidden']) {
    const p = makePage({ news });
    p.install(copy());
    const box = p.box();
    check(box && box.parentNode === p.doc.body, 'a fixed place without the column (' + news + ')');
    check(box.getAttribute('data-place') === 'fixed' && box.style.position === 'fixed' && box.style.right === '50px' &&
      box.style.top === '75px', 'where the game\'s column would be, below its version bar');
  }
  console.log('PASS fixed-fallback');
}
{
  const p = makePage();
  p.install(copy());
  p.win.location.hash = '#/addons/';
  p.tick();
  check(!p.box(), 'only on the home page');
  p.win.location.hash = '#/';
  p.tick();
  check(p.box(), 'back on the home page');
  p.win.gScope = { InGame: true };
  p.tick();
  check(!p.box(), 'not over a game');
  console.log('PASS home-only');
}
{
  const p = makePage();
  p.install(copy());
  const hide = p.box().all().find((e) => e.getAttribute('data-id') === 'hide');
  hide.onclick();
  check(!p.box(), 'hide removes the box');
  check(p.runs[0] === 'if NativeLoaderBranchNotice then NativeLoaderBranchNotice.Open("hide") end', 'and tells the menu Lua');
  p.tick();
  check(!p.box(), 'and it stays away');
  p.install(copy()); // the menu Lua's timer, before it heard of the click
  check(!p.box(), 'a text sent before the menu Lua heard of the click does not bring it back');
  const r = makePage();
  r.install(copy());
  vm.runInContext('if (window.NativeLoaderBranchNotice) { window.NativeLoaderBranchNotice.hidden = true; window.NativeLoaderBranchNotice.place(); }',
    vm.createContext(r.win));
  check(!r.box(), 'the menu Lua\'s hide removes it');
  const q = makePage();
  q.install(copy());
  q.install(copy({ off: true }));
  check(!q.box(), 'off from the menu Lua removes it');
  console.log('PASS hide');
}
{
  const p = makePage();
  p.install(copy());
  p.install(copy({ title: 'Other language title' }));
  check(p.intervals.length === 1, 'installed once per page');
  check(p.doc.body.all().filter((e) => e.id === 'native-loader-branch-notice').length === 1, 'one box');
  check(p.box().textContent.indexOf('Other language title') === 0, 'rebuilt with new text');
  console.log('PASS reinstall');
}
{
  const p = makePage();
  p.install(copy({ buttons: [{ id: 'release', label: 'GitHub', primary: true }, { id: 'mirror', label: 'Baidu', primary: false }] }));
  const b = buttons(p.box());
  check(b.length === 2 && b[0].textContent === 'GitHub' && b[1].textContent === 'Baidu', 'GitHub first, then Baidu');
  b[1].onclick();
  check(p.runs[0] === 'if NativeLoaderBranchNotice then NativeLoaderBranchNotice.Open("mirror") end', 'the Baidu button by name');
  const q = makePage();
  q.install(copy({ buttons: [], ready: 'Your loader (1.0.4) already runs there' }));
  check(buttons(q.box()).length === 0 && q.box().textContent.indexOf('already runs there') > 0, 'no buttons with a ready loader');
  console.log('PASS buttons');
}
{
  // Angular's ng-view builds the home page again after a navigation: a new column, the box still in the old one.
  const p = makePage();
  p.install(copy());
  const old = p.news;
  p.doc.body.removeChild(old);
  const fresh = p.doc.createElement('div'); fresh.className = 'news'; p.doc.body.appendChild(fresh);
  const freshWarning = p.doc.createElement('div'); freshWarning.className = 'news_disclaimer'; fresh.appendChild(freshWarning);
  p.tick();
  check(p.box() && p.box().parentNode === fresh && freshWarning.nextSibling === p.box(), 'moves under the new column\'s warning');
  check(old.children.every((e) => e.id !== 'native-loader-branch-notice'), 'and out of the old one');
  // The news arrives late: the box first at the end of the column, then the game's warning shows.
  const q = makePage({ warning: 'hidden' });
  q.install(copy());
  check(q.box().getAttribute('data-place') === 'news', 'in the column while the warning is hidden');
  q.warning.layout.visible = true;
  q.tick();
  check(q.warning.nextSibling === q.box() && q.box().getAttribute('data-place') === 'below', 'under the warning once it shows');
  console.log('PASS rebuilt-column');
}
{
  const p = makePage({ diagnostics: true });
  p.install(copy());
  const right = parseFloat(p.diagnostics.style.right);
  check(right >= 1920 - 1250 + 12, 'the loader\'s diagnostics panel moves left of the box: ' + p.diagnostics.style.right);
  p.win.location.hash = '#/addons/';
  p.tick();
  check(p.diagnostics.style.right === '', 'and goes back when the box goes');
  console.log('PASS diagnostics');
}
{
  const p = makePage({ height: 900 });
  p.install(copy());
  check(p.box().style.maxHeight === (900 - 626 - 8) + 'px' && p.box().style.overflowY === 'auto', 'scrolls on a short window: ' + p.box().style.maxHeight);
  console.log('PASS short-window');
}
{
  const p = makePage({ throwing: true });
  p.install(copy());
  p.tick();
  check(!p.box(), 'an unexpected page shows nothing and raises nothing');
  const q = makePage();
  delete q.win.lua;
  q.install(copy());
  buttons(q.box())[0].onclick();
  check(true, 'a missing bridge raises nothing');
  console.log('PASS robust');
}
