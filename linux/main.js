// Skyglide for Linux: same voice agent, same tools. Input: xdotool on X11,
// ydotool (daemon + /dev/uinput) on native Wayland, where xdotool cannot
// drive windows. AT-SPI gives exact control labels when available.
const { app, BrowserWindow, Tray, Menu, ipcMain, desktopCapturer, screen, globalShortcut, shell, clipboard, dialog, safeStorage } = require('electron');
const { spawn, execFile } = require('child_process');
const path = require('path'); const fs = require('fs');
const { keyCombo, modifierOnly, toPx, glideArgs, clickArgs, scrollArgs, regions, atspiControls,
  isWayland, ydMove, ydClickSeq, ydKeyArgs, ydHoldArgs, ydRepeatArgs, ydScrollSeq } = require('./tools');
// Shared modules live in ../shared in the repo and ./shared inside
// the packaged app (electron-builder files mapping); try both.
const sharedRequire = (name) => {
  try { return require('./shared/' + name); }
  catch { return require('../shared/' + name); }
};
const perf = sharedRequire('perf'); // speed+accuracy core, bench/tasks.js
const { MiniWS } = sharedRequire('miniws'); // Electron main has no global WebSocket
const cdpRun = sharedRequire('cdp').createCdp(MiniWS);
// History+undo is shared with Windows; if packaging ever drops it, the app
// still runs, just without history (never crash over a log file).
let history = null, schedules = null, regionMod = null, demoMod = null, filesMod = null;
try {
  history = sharedRequire('history')
    .createHistory(path.join(require('os').homedir(), '.skyglide-history.json'));
  schedules = sharedRequire('schedule')
    .createSchedules(path.join(require('os').homedir(), '.skyglide-schedules.json'));
  regionMod = sharedRequire('region');
  demoMod = sharedRequire('demo');
  filesMod = sharedRequire('files');
} catch {}
let pendingRegion = null; // next observe() returns this zoomed crop
// Multi-monitor: screenshots/coords follow the cursor display until
// look_display pins another one (shared/displays.js).
let displaysMod = null, pinnedDisplayId = null;
try { displaysMod = sharedRequire('displays'); } catch {}
function activeDisplay() {
  const cursor = screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
  return displaysMod
    ? displaysMod.activeDisplay(screen.getAllDisplays(), pinnedDisplayId, cursor)
    : cursor;
}
function displayTool(name, a) {
  if (!displaysMod) return 'error: display picker unavailable';
  const all = screen.getAllDisplays();
  if (name === 'list_displays') {
    const cursor = screen.getDisplayNearestPoint(screen.getCursorScreenPoint());
    return displaysMod.describeDisplays(all, cursor.id, pinnedDisplayId);
  }
  const r = displaysMod.lookDisplay(all, Number(a.index));
  if (r.error) return r.error;
  pinnedDisplayId = r.pinnedId;
  lastThumb = null; controlCache = new Map(); // coords now mean another screen
  return r.message;
}
// Opt-in anonymous counter (shared/counter.js); guarded like the rest.
let counter = null;
try {
  counter = sharedRequire('counter').createCounter({
    file: path.join(require('os').homedir(), '.skyglide-counter.json'),
    platform: 'linux', arch: process.arch,
    appVersion: app.getVersion(), osVersion: require('os').release(),
  });
} catch {}

let panel, overlay, tray, bar, overlayTimer, connected = false, speedSide = 768;
// Hide the overlay after a quiet spell, but never while connected: the
// Stop button lives there, and a caption timer used to hide it mid-task.
function armOverlayHide(ms) {
  clearTimeout(overlayTimer);
  overlayTimer = setTimeout(() => {
    if (!overlay || overlay.isDestroyed()) return;
    overlay.webContents.send('cursor-hide');
    if (!connected) overlay.hide();
  }, ms);
}

let controlCache = new Map(), lastThumb = null, omniFailedAt = 0;

// Run a helper, never throw: an "error: ..." result is shown to the model so
// it retries a different way instead of believing a click that never happened.
function run(cmd, args, input, timeoutMs) {
  return new Promise((resolve) => {
    const child = execFile(cmd, args, { timeout: timeoutMs || 15000 }, (err, stdout, stderr) => {
      if (err) {
        const hint = err.code === 'ENOENT'
          ? cmd + ' not installed — install it (e.g. sudo apt install ' + cmd + ') for mouse/keyboard control'
          : String(stderr || err.message).trim().slice(0, 200);
        resolve('error: ' + hint);
      } else resolve(String(stdout || '').trim());
    });
    // A helper that exits before reading stdin EPIPEs here; unhandled, that
    // reached the error dialog and froze the app mid-task.
    child.stdin.on('error', () => {});
    child.stdin.end(input || '');
  });
}
const xdo = (args, input) => run('xdotool', args, input);
const WAYLAND = isWayland(process.env);
// Run ydotool argv sequence in order; first error wins and says what to fix.
async function ydSeq(seq) {
  for (const args of seq) {
    const r = await run('ydotool', args);
    if (r.startsWith('error:'))
      return r + ' (Wayland input needs ydotool + the ydotoold daemon running)';
  }
  return '';
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let overlayDisplayId = null;
// Overlay is one window: park it on the display screenshots/coords mean,
// or cursor/write/highlight land on the primary while clicks hit monitor 2.
function fitOverlay() {
  if (!overlay || overlay.isDestroyed()) return;
  const d = activeDisplay();
  if (overlayDisplayId !== d.id) { overlayDisplayId = d.id; overlay.setBounds(d.bounds); }
}
function showCursor(x, y, ms) {
  if (!overlay || overlay.isDestroyed() || x == null || y == null) return;
  fitOverlay();
  overlay.webContents.send('cursor', { x, y, ms: ms || 0 });
  if (!overlay.isVisible()) overlay.showInactive();
  armOverlayHide(5000);
}
// Electron bounds/cursor are DIP; xdotool wants physical pixels. At
// 125/150% scaling the old code clicked DIP numbers as pixels and landed
// short. dipToScreenPoint converts per-display on X11; on Wayland it is
// unsupported and ydotool absolute moves are logical, so identity there.
function physPoint(nx, ny) {
  const d = activeDisplay().bounds;
  const dip = { x: toPx(nx, d.x, d.width), y: toPx(ny, d.y, d.height) };
  if (WAYLAND) return dip;
  try { return screen.dipToScreenPoint(dip); } catch { return dip; }
}
function cursorPhys() {
  const dip = screen.getCursorScreenPoint();
  if (WAYLAND) return dip;
  try { return screen.dipToScreenPoint(dip); } catch { return dip; }
}
const glideFast = () => speedSide === 896;
function glideTo(to, extraMs, from) {
  const steps = perf.glideSteps(from || cursorPhys(), to, glideFast(), extraMs || 0);
  // ydotool steps are separate spawns: cap them, keep the exact final.
  return WAYLAND && steps.length > 4
    ? [steps[Math.floor(steps.length / 3)], steps[Math.floor(2 * steps.length / 3)], steps[steps.length - 1]]
    : steps;
}
function glideMsTo(to, extraMs) {
  const c = cursorPhys();
  const ms = perf.glideMs(Math.hypot(to.x - c.x, to.y - c.y), glideFast());
  return ms && extraMs ? ms + extraMs : ms;
}

// Capture what an undo would need to put back, before the tool runs.
async function captureBefore(name, a) {
  try {
    if (name === 'set_clipboard') return { clipboard: clipboard.readText() };
    if (name === 'save_routine' && a.name) {
      const file = path.join(app.getPath('home'), '.skyglide-memory.json');
      const all = JSON.parse(fs.readFileSync(file, 'utf8'));
      return { routineSteps: all[String(a.name).replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase()] ?? null };
    }
    if (name === 'type' && !a.clear_first && !WAYLAND) {
      const win = await xdo(['getactivewindow']);
      return { window: win && !win.startsWith('error:') ? win.trim() : null };
    }
    if (name === 'type' && a.clear_first) {
      // Read the field we are about to replace: select-all + copy, then put
      // the user's clipboard back. The type tool re-selects before typing.
      const saved = clipboard.readText();
      // Sentinel: if copy fails (no selection), clipboard still holds the
      // sentinel, not the user's old clipboard — undo must not paste that
      // into the field as if it were the replaced text.
      const sentinel = ' skyglide-capture-' + Date.now();
      clipboard.writeText(sentinel);
      if (WAYLAND) {
        // xdotool cannot read the field here; ydotool keys can.
        const seq = [];
        if (a.x != null && a.y != null) {
          const pt = physPoint(a.x, a.y);
          seq.push(...ydClickSeq(pt.x, pt.y, 1, 1, glideTo(pt)));
        }
        seq.push(ydKeyArgs('ctrl+a'), ydKeyArgs('ctrl+c'));
        await ydSeq(seq); await sleep(60);
      } else {
        const args = [];
        if (a.x != null && a.y != null) {
          const pt = physPoint(a.x, a.y);
          args.push(...clickArgs(pt.x, pt.y, 1, 1, glideTo(pt)));
        }
        // One xdotool run, not three spawns + JS sleeps (~350ms saved).
        args.push('key', 'ctrl+a', 'sleep', '0.06', 'key', 'ctrl+c', 'sleep', '0.06');
        await xdo(args);
      }
      const fieldText = clipboard.readText();
      clipboard.writeText(saved);
      return fieldText === sentinel ? {} : { fieldText };
    }
  } catch {}
  return {};
}

// Perform one undo descriptor from shared/history.js.
async function performUndo(u) {
  switch (u.kind) {
    case 'clipboard': clipboard.writeText(u.text); return 'clipboard restored';
    case 'routine': {
      const file = path.join(app.getPath('home'), '.skyglide-memory.json');
      let all = {}; try { all = JSON.parse(fs.readFileSync(file, 'utf8')); } catch {}
      if (!all || typeof all !== 'object' || Array.isArray(all)) all = {};
      if (u.steps == null) delete all[u.name]; else all[u.name] = u.steps;
      fs.writeFileSync(file, JSON.stringify(all), { mode: 0o600 });
      try { fs.chmodSync(file, 0o600); } catch {}
      return 'routine restored';
    }
    case 'backspace': {
      if (u.window) {
        const win = await xdo(['getactivewindow']);
        if (win && !win.startsWith('error:') && win.trim() !== u.window)
          return 'error: focus moved to another window — click back into the field and ask again';
      }
      const n = Math.min(10000, u.count);
      const r = WAYLAND
        ? await ydSeq([ydRepeatArgs('backspace', n)])
        : await xdo(['key', '--repeat', String(n), '--delay', '0', 'BackSpace']);
      return r.startsWith('error:') ? r : 'typed text deleted';
    }
    case 'restore_text': {
      const saved = clipboard.readText();
      clipboard.writeText(u.text);
      let r;
      if (WAYLAND) {
        r = await ydSeq([ydKeyArgs('ctrl+a')]); await sleep(60);
        r = await ydSeq([ydKeyArgs('ctrl+v')]); await sleep(60);
      } else {
        await xdo(['key', 'ctrl+a']); await sleep(60);
        r = await xdo(['key', 'ctrl+v']); await sleep(60);
      }
      clipboard.writeText(saved);
      return r.startsWith('error:') ? r : 'field text restored';
    }
    case 'move_back': {
      // u.to is the path as the model said it ("~/Downloads/x"): expand
      // it or rename targets a literal "~" folder in the cwd.
      const from = filesMod ? filesMod.expand(u.from) : u.from;
      const to = filesMod ? filesMod.expand(u.to) : u.to;
      try {
        if (fs.existsSync(to)) return 'error: ' + to + ' exists again, not overwriting';
        fs.renameSync(from, to);
        // Un-trashing left the .trashinfo behind: the desktop Trash UI
        // kept showing a ghost entry for a file that is back home.
        const info = from.replace(/\/files\/([^/]+)$/, '/info/$1.trashinfo');
        if (info !== from) try { fs.rmSync(info, { force: true }); } catch {}
        return 'moved back to ' + to;
      } catch (e) { return 'error: ' + e.message; }
    }
    case 'remove_empty_folder':
      try { fs.rmdirSync(filesMod ? filesMod.expand(u.path) : u.path); return 'folder removed'; }
      catch (e) { return 'error: ' + e.message; }
    default: return 'error: cannot undo ' + u.kind;
  }
}

async function tool(name, a) {
  if (name === 'history') return history ? history.list(a.count) : 'error: history unavailable';
  if (name === 'undo') return history ? history.undoLast(performUndo) : 'error: history unavailable';
  if (name === 'list_schedules') return schedules ? schedules.list() : 'error: schedules unavailable';
  if (name === 'cancel_schedule') return schedules ? schedules.cancel(a.name) : 'error: schedules unavailable';
  if (name === 'schedule_routine') {
    if (!schedules) return 'error: schedules unavailable';
    // Only routines the user saved on purpose can run unattended later.
    let all = {};
    try { all = JSON.parse(fs.readFileSync(
      path.join(app.getPath('home'), '.skyglide-memory.json'), 'utf8')); } catch {}
    const savedRoutine = all[String(a.name || '').replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase()];
    if (typeof savedRoutine !== 'string' || !savedRoutine.trim())
      return 'error: no saved routine "' + a.name + '" — save_routine first, then schedule it';
    return schedules.add(a.name, a.spec);
  }
  if (name === 'list_displays' || name === 'look_display')
    return displayTool(name, a);
  if (name === 'look_region') {
    if (!regionMod) return 'error: region zoom unavailable';
    pendingRegion = regionMod.clampRegion(a);
    return 'zooming into region x ' + pendingRegion.x + '...' +
      (pendingRegion.x + pendingRegion.w) + ', y ' + pendingRegion.y + '...' +
      (pendingRegion.y + pendingRegion.h) + ' — look_again to see it';
  }
  if (name === 'demo') {
    if (!demoMod) return 'error: demo unavailable';
    return demoMod.runDemo(
      (n, args) => toolInner(n, args), sleep,
      (text) => {
        if (overlay && !overlay.isDestroyed()) {
          overlay.webContents.send('caption', text); overlay.showInactive();
        }
      });
  }
  const before = history ? await captureBefore(name, a) : {};
  const result = await toolInner(name, a);
  if (name === 'move_file' && String(result).startsWith('Moved to '))
    before.movedTo = String(result).slice('Moved to '.length);
  if (name === 'trash_file' && String(result).includes(' at /'))
    before.trashedTo = String(result).split(' at ').pop();
  if (history) history.record(name, a, result, before);
  return result;
}

// save_screenshot, like Mac: full-res PNG in Pictures, optional 0-999 crop,
// never overwrites. Returns the path so the model can tell the user.
async function saveScreenshot(a) {
  const display = activeDisplay();
  const sources = await desktopCapturer.getSources({ types: ['screen'],
    thumbnailSize: { width: display.size.width, height: display.size.height } });
  const source = sources.find((x) => String(x.display_id) === String(display.id)) ||
    (sources.length === 1 ? sources[0] : null); // never picture the wrong monitor
  if (!source) return 'error: no screen to capture';
  let img = source.thumbnail;
  if (['left', 'top', 'right', 'bottom'].some((k) => a[k] != null)) {
    const size = img.getSize(), cl = (v) => Math.min(999, Math.max(0, Number(v) || 0)) / 999;
    const x = Math.round(cl(a.left) * size.width), y = Math.round(cl(a.top) * size.height);
    const w = Math.round(cl(a.right ?? 999) * size.width) - x;
    const h = Math.round(cl(a.bottom ?? 999) * size.height) - y;
    if (w < 8 || h < 8) return 'error: that area is empty — give left, top, right, bottom';
    img = img.crop({ x, y, width: w, height: h });
  }
  let folder;
  try { folder = app.getPath('pictures'); } catch { folder = app.getPath('home'); }
  const t = new Date(), p2 = (n) => String(n).padStart(2, '0');
  const base = `Screenshot ${t.getFullYear()}-${p2(t.getMonth() + 1)}-${p2(t.getDate())} at ${p2(t.getHours())}.${p2(t.getMinutes())}.${p2(t.getSeconds())}`;
  fs.mkdirSync(folder, { recursive: true }); // fresh profile may have no Pictures yet
  const png = img.toPNG(); let file;
  for (let i = 1; ; i++) { // wx: exists-then-write raced a same-second shot
    file = path.join(folder, base + (i > 1 ? ` (${i})` : '') + '.png');
    try { fs.writeFileSync(file, png, { flag: 'wx' }); break; }
    catch (e) { if (e.code !== 'EEXIST') throw e; }
  }
  return 'Saved screenshot to ' + file;
}
// Held key/mouse must never stick: Esc, disconnect and quit all release.
let heldKeys = new Set(), heldMouse = false;

async function releaseHeld() {
  const keys = [...heldKeys]; heldKeys.clear();
  const mouse = heldMouse; heldMouse = false;
  try {
    if (WAYLAND) {
      const seq = keys.map((k) => ydHoldArgs(k, false)).filter(Boolean);
      if (mouse) seq.push(['click', '0x80']);
      if (seq.length) await ydSeq(seq);
    } else {
      const args = [];
      for (const k of keys) { const c = keyCombo(k); if (c) args.push('keyup', c); }
      if (mouse) args.push('mouseup', '1');
      if (args.length) await xdo(args);
    }
  } catch {}
}
async function toolInner(name, a) {
  // Missing coords used to click the top-left corner and report success.
  const needXY = ['click','double_click','triple_click','right_click','middle_click','move','drag_and_drop','highlight','write'];
  if (needXY.includes(name) && (!Number.isFinite(a.x) || !Number.isFinite(a.y)))
    return 'error: ' + name + ' needs x and y (0-999) — look_again first';
  if (name === 'drag_and_drop' && (!Number.isFinite(a.destination_x) || !Number.isFinite(a.destination_y)))
    return 'error: drag_and_drop needs destination_x and destination_y';
  // Optional coords, when given, must be real numbers: NaN used to mean
  // the top-left corner for scroll/type/mouse_down.
  if (['scroll','type','mouse_down','mouse_up'].includes(name) &&
      ((a.x != null && !Number.isFinite(a.x)) || (a.y != null && !Number.isFinite(a.y))))
    return 'error: ' + name + ' x/y must be numbers (0-999)';
  // Half a coordinate pair was silently ignored (type) or defaulted to
  // screen centre (scroll): the action landed somewhere unnamed.
  if (['scroll','type','mouse_down','mouse_up'].includes(name) &&
      (a.x == null) !== (a.y == null))
    return 'error: ' + name + ' needs both x and y, or neither';
  if (name === 'type' && !String(a.text ?? '') && !a.clear_first && !a.press_enter)
    return 'error: type needs text';
  if (name === 'type' && String(a.text ?? '').length > 10000)
    return 'error: type text too long (max 10000 chars) — use set_clipboard and paste';
  if (name === 'write' && !String(a.text ?? '').trim())
    return 'error: write needs text';
  if (name === 'highlight' && ((a.width != null && !(Number(a.width) > 0)) ||
      (a.height != null && !(Number(a.height) > 0))))
    return 'error: highlight width/height must be positive (0-999)';
  if (['click','double_click','triple_click','right_click','middle_click'].includes(name) && a.x != null && a.y != null) {
    const d0 = activeDisplay().bounds; // snap pixel guess to AX centre within 30px
    const snapped = perf.snapPoint(a.x, a.y, [...controlCache.values()], d0.width, d0.height);
    a.x = snapped.x; a.y = snapped.y;
  }
  const target = a.x != null && a.y != null ? physPoint(a.x, a.y) : null;
  if (target && ['click','double_click','triple_click','right_click','middle_click','move','scroll','drag_and_drop','mouse_down','mouse_up','type'].includes(name))
    showCursor(a.x, a.y, glideMsTo(target));  const ok = (r, msg) => (r.startsWith('error:') ? r : msg);
  switch (name) {
    case 'click': case 'double_click': case 'triple_click': case 'right_click': case 'middle_click': {
      const btn = name === 'right_click' ? 3 : name === 'middle_click' ? 2 : 1;
      const clicks = name === 'double_click' ? 2 : name === 'triple_click' ? 3 : 1;
      return ok(WAYLAND ? await ydSeq(ydClickSeq(target.x, target.y, btn, clicks, glideTo(target)))
        : await xdo(clickArgs(target.x, target.y, btn, clicks, glideTo(target))), 'clicked');
    }
    case 'click_named': {
      // Cache holds AT-SPI controls (exact labels) + OmniParser icons.
      const m = perf.matchControl([...controlCache.values()], a.label || '');
      if (m.error) return m.error + ' (or click by coordinates)';
      const c = m.control;
      const pt = physPoint(c.x, c.y);
      showCursor(c.x, c.y, glideMsTo(pt));
      return ok(WAYLAND ? await ydSeq(ydClickSeq(pt.x, pt.y, 1, 1, glideTo(pt)))
        : await xdo(clickArgs(pt.x, pt.y, 1, 1, glideTo(pt))), 'clicked ' + c.label);
    }
    case 'move': return ok(WAYLAND ? await ydSeq(glideTo(target).map((st) => ydMove(st.x, st.y)))
      : await xdo(glideArgs(target.x, target.y, glideTo(target))), 'moved');
    case 'drag_and_drop': {
      const dest = physPoint(a.destination_x, a.destination_y);
      if (WAYLAND) return ok(await ydSeq([...glideTo(target).map((st) => ydMove(st.x, st.y)),
        ['click', '0x40'], ...glideTo(dest, 120, target).map((st) => ydMove(st.x, st.y)),
        ['click', '0x80']]), 'dragged');
      // One xdotool process, not three: each spawn costs ~40ms. Glide in,
      // brief grab pause, slower held glide, release on arrival.
      const r = await xdo([...glideArgs(target.x, target.y, glideTo(target)), 'mousedown', '1',
        'sleep', '0.05', ...glideArgs(dest.x, dest.y, perf.glideSteps(target, dest, glideFast(), 120)),
        'mouseup', '1']);
      return ok(r, 'dragged');
    }
    case 'type': {
      if (WAYLAND) {
        const seq = [];
        if (target) seq.push(...ydClickSeq(target.x, target.y, 1, 1, glideTo(target)));
        if (a.clear_first) seq.push(ydKeyArgs('ctrl+a'));
        seq.push(['type', '--key-delay', '0', '--', String(a.text ?? '')]);
        if (a.press_enter) seq.push(ydKeyArgs('enter'));
        return ok(await ydSeq(seq), 'typed');
      }
      // Click + clear + type + enter in ONE xdotool run (was up to 4 spawns).
      const args = [];
      if (target) args.push(...clickArgs(target.x, target.y, 1, 1, glideTo(target)));
      if (a.clear_first) args.push('key', 'ctrl+a');
      // xdotool type is exact text; --clearmodifiers avoids stuck modifiers.
      args.push('type', '--clearmodifiers', '--delay', '0', '--', String(a.text ?? ''));
      if (a.press_enter) args.push('key', 'Return');
      return ok(await xdo(args), 'typed');
    }
    case 'hotkey': case 'press_key': {
      if (modifierOnly(a.keys || a.key))
        return 'error: "' + (a.keys || a.key) + '" is only modifiers — add a key, or use key_down to hold them';
      const times = Math.min(50, Math.max(1, Math.round(Number(a.times)) || 1));
      if (WAYLAND) {
        const args = ydRepeatArgs(a.keys || a.key, times);
        if (!args) return 'error: unknown key in "' + (a.keys || a.key) + '"';
        return ok(await ydSeq([args]), 'pressed');
      }
      const combo = keyCombo(a.keys || a.key);
      if (!combo) return 'error: unknown key in "' + (a.keys || a.key) + '"';
      const args = ['key', '--repeat', String(times), '--delay', '15', combo];
      return ok(await xdo(args), 'pressed');
    }
    case 'scroll': {
      const dir = String(a.direction || 'down').toLowerCase();
      if (!['up','down','left','right'].includes(dir))
        return 'error: scroll direction must be up/down/left/right, not "' + a.direction + '"';
      const pt = target || physPoint(500, 500);
      if (WAYLAND) return ok(await ydSeq(
        [...glideTo(pt).map((st) => ydMove(st.x, st.y)), ...ydScrollSeq(dir, a.amount)]), 'scrolled');
      return ok(await xdo(scrollArgs(pt.x, pt.y, dir, a.amount, glideTo(pt))), 'scrolled');
    }
    case 'tile_windows': return tileWindows(
      String(a.layout || 'quadrants').toLowerCase().replace(/[\s-]+/g, '_'), String(a.app || ''));
    case 'open_app': {
      // PATH binary first, then a .desktop id via gtk-launch. Verify one
      // exists instead of reporting "opening" for an app that never starts.
      const name = String(a.name || '').trim();
      if (!name) return 'error: no app name given';
      // open_app spawns a PATH binary: "shutdown"/"reboot" are not apps,
      // and bare `shutdown` powers off in a minute on systemd.
      if (/^(shutdown|reboot|poweroff|halt|init|systemctl|loginctl|gnome-session-quit|pkill|killall|dbus-send|qdbus|pkexec|sudo|doas|xkill)$/i.test(name))
        return 'error: "' + name + '" is a system power command, not an app — ask the user to do that themselves';
      // A path is not an app name: spawning /tmp/whatever the screen
      // suggested is how a prompt injection runs code. PATH/.desktop only.
      if (name.includes('/') || name.includes('\\'))
        return 'error: open_app takes an app name, not a path';
      // "Firefox" is how people say it; the binary is lowercase firefox.
      // Spoken names for common apps map to their binary, like Windows.
      const alias = { 'google chrome': 'google-chrome', chrome: 'google-chrome',
        'visual studio code': 'code', vscode: 'code', 'file explorer': 'nautilus',
        files: 'nautilus', 'microsoft edge': 'microsoft-edge', edge: 'microsoft-edge',
        'mozilla firefox': 'firefox', 'brave browser': 'brave-browser',
        brave: 'brave-browser', calculator: 'gnome-calculator',
        settings: 'gnome-control-center', 'text editor': 'gnome-text-editor',
        word: 'libreoffice', excel: 'libreoffice', powerpoint: 'libreoffice',
        'libreoffice writer': 'libreoffice', 'libreoffice calc': 'libreoffice',
        'image viewer': 'loupe', photos: 'loupe', music: 'rhythmbox',
        videos: 'totem', mail: 'thunderbird' }[name.toLowerCase()];
      // "Brave Browser" / "GNOME Terminal" binaries are hyphenated or
      // squashed lowercase; trying only the spoken name found nothing.
      const squashed = name.toLowerCase().replace(/[^a-z0-9]+/g, '');
      const hyphenated = name.toLowerCase().replace(/[^a-z0-9]+/g, '-')
        .replace(/^-|-$/g, '');
      const candidates = [...new Set([alias, name, name.toLowerCase(),
        hyphenated, squashed,
        ...(name.toLowerCase() === 'terminal'
          ? ['gnome-terminal', 'konsole', 'xfce4-terminal', 'xterm'] : []),
        ...(name.toLowerCase() === 'calculator' ? ['kcalc'] : []),
        ...(name.toLowerCase() === 'image viewer' ? ['eog'] : [])]
        .filter(Boolean))];
      // One sh for all candidates (was a spawn each, duplicates included).
      // command -v also names shell builtins ("echo"): only a real path
      // can be spawned, anything else reported "opening" and did nothing.
      const found = await run('sh', ['-c',
        'for c in "$@"; do p=$(command -v -- "$c" 2>/dev/null); ' +
        'case "$p" in /*) echo "$p"; exit 0;; esac; done', 'sh', ...candidates]);
      if (found && !found.startsWith('error:')) {
        spawn(found.split('\n')[0], [], { detached: true, stdio: 'ignore' })
          .on('error', () => {}).unref();
        return 'opening ' + name;
      }
      if (name.startsWith('-')) return 'error: no app "' + name + '" found';
      const launched = await run('gtk-launch', [name]);
      if (!launched.startsWith('error:')) return 'opening ' + name;
      return 'error: no app "' + name + '" found — use its binary or .desktop name (e.g. firefox, org.gnome.Nautilus)';
    }
    case 'navigate': {
      const url = perf.webUrl(a.url);
      if (!url) return 'error: only http and https links can be opened';
      try { await shell.openExternal(url); }
      catch { return 'error: could not open ' + url + ' in the default browser'; }
      return 'opening ' + url;
    }
    case 'write': case 'highlight': case 'clear_annotations':
      if (!overlay || overlay.isDestroyed()) return 'overlay gone';
      fitOverlay();
      overlay.webContents.send(name, a); overlay.showInactive();
      armOverlayHide(30000);
      return name === 'clear_annotations' ? 'cleared' : 'shown';
    case 'confirm': {
      const r = await dialog.showMessageBox(panel, { type: 'question', title: 'Skyglide review',
        message: 'Review before I continue', detail: String(a.message || '').slice(0, 2000),
        buttons: ['Approve', 'Cancel'], defaultId: 1, cancelId: 1, noLink: true });
      return r.response === 0 ? 'approved' : 'cancelled';
    }
    case 'go_back': case 'go_forward': {
      const combo = name === 'go_back' ? 'alt+left' : 'alt+right';
      return ok(WAYLAND ? await ydSeq([ydKeyArgs(combo)])
        : await xdo(['key', keyCombo(combo)]), name === 'go_back' ? 'went back' : 'went forward');
    }
    case 'show_desktop':
      return ok(WAYLAND ? await ydSeq([ydKeyArgs('super+d')])
        : await xdo(['key', 'super+d']), 'desktop showing');
    case 'system_key': {
      const key = { volumeup: 'volume_up', vol_up: 'volume_up',
        volumedown: 'volume_down', vol_down: 'volume_down',
        playpause: 'play_pause', play: 'play_pause', pause_media: 'play_pause',
        nexttrack: 'next_track', previoustrack: 'previous_track',
        prev_track: 'previous_track', brightnessup: 'brightness_up',
        brightnessdown: 'brightness_down' }[
        String(a.key || '').toLowerCase().replace(/[\s-]+/g, '_')] ||
        String(a.key || '').toLowerCase().replace(/[\s-]+/g, '_');
      if (!['volume_up','volume_down','mute','play_pause','next_track','previous_track','brightness_up','brightness_down'].includes(key))
        return 'error: unknown system key "' + a.key + '"';
      const times = Math.min(16, Math.max(1, Math.round(Number(a.times)) || 1));
      return ok(WAYLAND ? await ydSeq([ydRepeatArgs(key, times)])
        : await xdo(['key', '--repeat', String(times), '--delay', '30', keyCombo(key)]),
        'pressed ' + key);
    }
    case 'key_down': case 'key_up': {
      const down = name === 'key_down';
      if (WAYLAND ? !ydHoldArgs(a.key, down) : !keyCombo(a.key))
        return 'error: unknown key "' + a.key + '"';
      if (down) heldKeys.add(String(a.key).toLowerCase());
      else heldKeys.delete(String(a.key).toLowerCase());
      return ok(WAYLAND ? await ydSeq([ydHoldArgs(a.key, down)])
        : await xdo([down ? 'keydown' : 'keyup', keyCombo(a.key)]),
        down ? 'holding ' + a.key : 'released ' + a.key);
    }
    case 'mouse_down': case 'mouse_up': {
      const down = name === 'mouse_down'; heldMouse = down;
      if (WAYLAND) {
        const seq = [];
        if (target) seq.push(...glideTo(target, down ? 0 : 120).map((st) => ydMove(st.x, st.y)));
        seq.push(['click', down ? '0x40' : '0x80']);
        return ok(await ydSeq(seq), down ? 'mouse held' : 'mouse released');
      }
      const args = [];
      if (target) args.push(...glideArgs(target.x, target.y, glideTo(target, down ? 0 : 120)));
      args.push(down ? 'mousedown' : 'mouseup', '1');
      return ok(await xdo(args), down ? 'mouse held' : 'mouse released');
    }
    case 'save_screenshot': return saveScreenshot(a);
    case 'look_again': return 'looking';
    case 'get_clipboard': {
      const t = clipboard.readText();
      if (!t) return 'Clipboard has no text';
      // A copied book went to the model whole; cap like read_file.
      return t.length > 8000 ? t.slice(0, /[\uD800-\uDBFF]/.test(t[7999]) ? 7999 : 8000) + '\n[truncated, ' + t.length + ' chars total]' : t; // never split a surrogate pair
    }
    case 'set_clipboard':
      if (a.text == null) return 'error: set_clipboard needs text';
      if (String(a.text).length > 50000) return 'error: set_clipboard text too long (max 50000 chars)';
      clipboard.writeText(String(a.text)); return 'Copied';
    case 'browser_open': case 'browser_read': case 'browser_click': case 'browser_type':
      return browser(name, a);
    case 'save_routine': case 'get_routine': case 'list_routines': {
      const file = path.join(app.getPath('home'), '.skyglide-memory.json');
      let all = {}; try { all = JSON.parse(fs.readFileSync(file, 'utf8')); } catch {}
      if (!all || typeof all !== 'object' || Array.isArray(all)) all = {};
      // Corrupt/hand-edited values: an object routine was returned to the
      // model as "[object Object]" steps. Keep string routines only.
      for (const k of Object.keys(all)) if (typeof all[k] !== 'string') delete all[k];
      if (name !== 'list_routines' && !String(a.name || '').trim())
        return 'error: routine needs a name';
      if (name === 'save_routine') {
        if (!String(a.steps || '').trim()) return 'error: routine needs steps';
        if (String(a.steps).length > 4000) return 'error: routine steps too long (max 4000 chars)';
        // Flatten+cap the name: a newline forged rows in list_routines.
        const rname = String(a.name).replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase();
        all[rname] = String(a.steps);
        fs.writeFileSync(file, JSON.stringify(all), { mode: 0o600 });
        try { fs.chmodSync(file, 0o600); } catch {}
        return 'saved: ' + rname; }
      if (name === 'list_routines') return Object.keys(all).join(', ') || 'No routines saved yet';
      const key = String(a.name).replace(/\s+/g, ' ').trim().slice(0, 80).toLowerCase();
      if (all[key]) return all[key];
      const q = new Set(String(a.name).toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean));
      let best = null, bestScore = 0;
      for (const [key, value] of Object.entries(all)) {
        const words = new Set((key + ' ' + value).toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean));
        const score = [...q].filter((w) => words.has(w)).length / Math.max(1, q.size);
        if (score > bestScore) { bestScore = score; best = [key, value]; }
      }
      return best && bestScore > 0.35
        ? `Closest saved routine '${best[0]}': ${best[1]}`
        : 'No routine named ' + a.name + '. Saved: ' + Object.keys(all).join(', ');
    }
    case 'wait': await sleep(Math.min(10, Math.max(0.5, Number(a.seconds) || 1)) * 1000); return 'waited';
    case 'list_files': return filesMod ? filesMod.list(a.path) : 'error: file tools unavailable';
    case 'find_files': return filesMod ? filesMod.find(a.name, a.path) : 'error: file tools unavailable';
    case 'move_file': return filesMod ? filesMod.move(a.from, a.to) : 'error: file tools unavailable';
    case 'make_folder': return filesMod ? filesMod.makeFolder(a.path) : 'error: file tools unavailable';
    case 'trash_file': return filesMod ? filesMod.trash(a.path) : 'error: file tools unavailable';
    case 'read_file': return filesMod ? filesMod.read(a.path) : 'error: file tools unavailable';
    default: return 'error: unknown tool ' + name;
  }
}

// Split screen via wmctrl: list windows, move/resize into regions.
async function tileWindows(layout, appName) {
  const wa = activeDisplay().workArea;
  const regs = regions(layout, wa);
  if (!regs) return 'error: unknown layout ' + layout;
  const list = await run('wmctrl', ['-lG']);
  if (list.startsWith('error:')) return list;
  const wins = list.split('\n').filter(Boolean).map((line) => {
    const m = line.match(/^(\S+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(\d+)\s+(\d+)\s+\S+\s+(.*)$/);
    return m ? { id: m[1], desktop: +m[2], title: m[7] } : null; // desktop -1 = sticky, on every workspace: tiling it moves it everywhere
  }).filter((w) => w && w.desktop !== -1 && !/skyglide/i.test(w.title) &&
    (!appName || w.title.toLowerCase().includes(appName.toLowerCase())));
  if (!wins.length) return 'error: no windows found to tile' + (appName ? ' for ' + appName : '');
  const n = Math.min(wins.length, regs.length);
  const moved = await Promise.all(regs.slice(0, n).map(([x, y, w, h], i) =>
    run('wmctrl', ['-i', '-r', wins[i].id, '-e', `0,${x},${y},${w},${h}`])));
  if (moved.every((r) => r.startsWith('error:')))
    return 'error: wmctrl could not move any window — is a tiling/fullscreen window focused?';
  return n < regs.length
    ? `partial: tiled ${n} window(s) into ${layout}; ${regs.length - n} more window(s) needed - open them (ctrl+n) and tile again`
    : `tiled ${n} window(s): ${layout}`;
}

// Chrome DevTools Protocol, same as Mac/Windows (shared/cdp.js).
async function browser(name, a) {
  if (name === 'browser_click' && !String(a.label || '').trim())
    return 'error: browser_click needs a label'; // empty matched first icon
  if (name === 'browser_open') {
    const url = perf.webUrl(a.url);
    if (!url) return 'error: only http and https links can be opened';
    a = { ...a, url };
  }
  if (name === 'browser_type' && a.text == null)
    return 'error: browser_type needs text';
  const list = async () => { try {
    return await (await fetch('http://127.0.0.1:9222/json/list',
      { signal: AbortSignal.timeout(2000) })).json();
  } catch { return null; } };
  if (!browser.cache) browser.cache = perf.cdpTargetCache(list);
  let targets = await browser.cache.get();
  if (!targets) {
    // Fail fast when no Chromium-family browser exists instead of polling
    // a dead port for 10 s while the user waits.
    const bin = await run('sh', ['-c',
      'command -v google-chrome || command -v google-chrome-stable || ' +
      'command -v chromium || command -v chromium-browser || command -v brave-browser']);
    if (!bin || bin.startsWith('error:'))
      return 'error: no Chrome/Chromium found for browser tools — install chromium, or use navigate + keyboard';
    const args = ['--remote-debugging-port=9222',
      '--user-data-dir=' + path.join(app.getPath('home'), '.skyglide-chrome'),
      '--no-first-run', '--no-default-browser-check', '--disable-dev-shm-usage',
      'about:blank']; // headless-shell creates no page target without a URL
    // Root (containers) cannot use the sandbox and Chrome refuses to start;
    // normal users keep it.
    if (process.getuid && process.getuid() === 0) args.push('--no-sandbox');
    spawn(bin.split('\n')[0], args, { detached: true, stdio: 'ignore' })
      .on('error', () => {}).unref();
    for (let i = 0; i < 100 && !targets; i++) { await sleep(100); browser.cache.invalidate(); targets = await browser.cache.get(); }
  }
  let page = (Array.isArray(targets) ? targets : []).find((t) => t.type === 'page' &&
    !/^(devtools|chrome-extension|chrome):/.test(t.url || ''));
  if (!page && Array.isArray(targets)) { // running Chrome with no tab: make one
    try {
      page = await (await fetch('http://127.0.0.1:9222/json/new?about:blank',
        { method: 'PUT', signal: AbortSignal.timeout(2000) })).json();
    } catch {}
  }
  if (!page?.webSocketDebuggerUrl) return 'error: Chrome/Chromium did not open';
  const js = {
    browser_open: `location.href=${JSON.stringify(a.url)};'opening'`,
    browser_read: perf.browserReadJs(3000),
    browser_click: perf.browserClickJs(a.label || ''),
    browser_type: perf.browserTypeJs(a.field || '', a.text || ''),
  }[name];
  const runJs = (expr) => cdpRun(page.webSocketDebuggerUrl, expr);
  const beforeUrl = name === 'browser_open' || name === 'browser_click'
    ? await runJs('location.href') : '';
  const result = await runJs(js);
  if (String(result).startsWith('error: browser')) browser.cache.invalidate();
  if (name === 'browser_open') {
    if (String(result).startsWith('error:')) return result;
    // Wait for the URL to actually change (the old poll saw the previous
    // page 'complete' and returned it); same-URL reloads finish by grace.
    for (let i = 0; i < 80; i++) {
      if (perf.pageReady(await runJs(perf.pageStateJs), beforeUrl, i)) break;
      await sleep(50);
    }
    return runJs(perf.browserReadJs(3000));
  }
  if (name === 'browser_click') {
    if (String(result).startsWith('not found') || String(result).startsWith('ambiguous'))
      return result + '\n' + perf.retryHint('browser_click', 'error');
    if (String(result).includes('(navigating)')) {
      for (let i = 0; i < 80; i++) {
        if (perf.pageReady(await runJs(perf.pageStateJs), beforeUrl, i)) break;
        await sleep(50);
      }
      return result + '\n' + await runJs(perf.browserReadJs(800));
    }
    // perf click JS already waited for change+quiet and appended verify text.
    return String(result).includes('(no page change seen)')
      ? result + '\n' + perf.retryHint('browser_click', 'unchanged') : result;
  }
  if (name === 'browser_type' && /^(not found|no field|error:)/.test(String(result)))
    return result + '\n' + perf.retryHint('browser_type', 'error');
  return result;
}

// Screenshot + diff crop, like Windows. AT-SPI controls (exact labels) and
// OmniParser icons merge into click_named; the picture is the fallback.
async function screenshot(force) {
  const display = activeDisplay();
  const scale = Math.min(1, (speedSide || 768) / Math.max(display.size.width, display.size.height));
  const sources = await desktopCapturer.getSources({
    types: ['screen'],
    thumbnailSize: { width: Math.round(display.size.width * scale), height: Math.round(display.size.height * scale) },
  });
  const source = sources.find((x) => String(x.display_id) === String(display.id)) ||
    (sources.length === 1 ? sources[0] : null); // never picture the wrong monitor
  if (!source) return null;
  const thumb = source.thumbnail, size = thumb.getSize();
  const grid = perf.gridFor(size.width, size.height);
  const small = thumb.resize({ width: grid.cols, height: grid.rows }).toBitmap();
  const thumbKey = display.id + ':' + size.width + 'x' + size.height;
  const diff = perf.diffBitmap(lastThumb?.key === thumbKey ? lastThumb.bmp : null,
    small, grid.cols, grid.rows);
  lastThumb = { key: thumbKey, bmp: small };
  // Unchanged: skip the JPEG encode + upload + model picture entirely.
  // Keep the captured frame: a missed click forces the picture, and
  // re-capturing the same screen cost a second desktopCapturer round-trip.
  if (diff.unchanged && !force) return { shot: null, note: '', unchanged: true, thumb };
  let note = '', shot = thumb;
  if (diff.crop) {
    const { x0, y0, x1, y1 } = diff.crop;
    shot = thumb.crop({ x: Math.round(x0 * size.width), y: Math.round(y0 * size.height),
      width: Math.max(1, Math.round((x1 - x0) * size.width)),
      height: Math.max(1, Math.round((y1 - y0) * size.height)) });
    note = `[Screen update crop: region x ${Math.round(x0 * 999)}...${Math.round(x1 * 999)}, ` +
      `y ${Math.round(y0 * 999)}...${Math.round(y1 * 999)} of the full screen; coordinates still 0-999.]`;
  }
  return { shot: shot.toJPEG(55).toString('base64'), note, unchanged: false, crop: diff.crop };
}
async function omniElements(shotBase64) {
  if (Date.now() - omniFailedAt < 60000 || !shotBase64) return [];
  try {
    const r = await fetch('http://127.0.0.1:8000/parse', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ image: shotBase64 }),
      signal: AbortSignal.timeout(600),
    });
    if (!r.ok) throw new Error('omni ' + r.status);
    const j = await r.json();
    return perf.normalizeIcons(j.elements);
  } catch { omniFailedAt = Date.now(); return []; }
}
let atspiEmptyAt = 0;
async function atspiElements() {
  // Exact labels from the accessibility tree (linux/atspi.py). Missing
  // python3-gi / a11y off prints [] in ~40ms; cache that for a minute so
  // observe does not pay a Python spawn every time for nothing.
  if (Date.now() - atspiEmptyAt < 60000) return [];
  const helper = path.join(__dirname, 'atspi.py')
    .replace(/app\.asar(?=\/)/, 'app.asar.unpacked'); // asarUnpack in package.json
  const out = await run('python3', [helper], '', 800);
  let list = [];
  try { list = JSON.parse(out); } catch {}
  // AT-SPI extents are physical pixels; bounds are DIP (X11 scaling).
  if (!WAYLAND && Array.isArray(list)) list = list.map((c) => {
    try { const dip = screen.screenToDipPoint({ x: c.x, y: c.y }); return { ...c, x: dip.x, y: dip.y }; }
    catch { return c; }
  });
  const controls = atspiControls(list, activeDisplay().bounds);
  if (!controls.length) atspiEmptyAt = Date.now();
  return controls;
}
async function observe(opts = {}) {
  if (pendingRegion && regionMod) {
    const region = pendingRegion; pendingRegion = null;
    try {
      const display = activeDisplay();
      const sources = await desktopCapturer.getSources({
        types: ['screen'],
        thumbnailSize: { width: display.size.width, height: display.size.height },
      });
      const source = sources.find((x) => String(x.display_id) === String(display.id)) ||
        (sources.length === 1 ? sources[0] : null); // never picture the wrong monitor
      if (source) {
        const size = source.thumbnail.getSize();
        let crop = source.thumbnail.crop(regionMod.toPixels(region, size.width, size.height));
        const cs = crop.getSize();
        if (cs.width < 1024) // upscale small text so the model can read it
          crop = crop.resize({ width: 1024, height: Math.round(cs.height * 1024 / cs.width) });
        return { text: regionMod.regionNote(region), shot: crop.toJPEG(80).toString('base64') };
      }
    } catch {}
    // Fall through to a normal observation rather than failing the task.
  }
  const [pic, atspi] = await Promise.all([
    screenshot(!!opts.force || !!opts.shot), atspiElements()]);
  if (pic?.unchanged) {
    const clickish = perf.missedClick(opts.acted);
    // Fresh AT-SPI controls are still exact even when pixels did not move:
    // discarding them left click_named resolving against a stale cache.
    const named = perf.cleanControls(atspi, 48);
    if (named.length)
      controlCache = new Map(named.map((c, i) =>
        [perf.norm(c.label) + '#' + i, { ...c, at: Date.now() }]));
    const list = named.length ? '\nControls on screen (click_named by label):\n' +
      named.map((c) => '- ' + (c.role ? c.role + ' ' : '') + '"' + c.label +
        '" (' + c.x + ',' + c.y + ')').join('\n') : '';
    if (!clickish)
      return { shot: null, text: 'Screen unchanged since the last picture.' + list };
    // A click that changed nothing forces the picture, like Mac: a hint
    // alone left the model retrying blind against the same screen.
    return { shot: pic.thumb ? pic.thumb.toJPEG(55).toString('base64') : null,
      text: perf.retryHint(opts.acted, 'unchanged') + list };
  }
  let text = pic?.note || '';
  // Rich exact AT-SPI controls already skip the picture below; paying an
  // OmniParser round-trip (1.5s when absent) for icons nobody will read
  // was pure wait. Windows already gates this on sparse controls.
  const icons = atspi.length >= 4 ? [] // Omni only when AX sparse (rich = exact)
    : perf.remapIcons(perf.cleanControls(await omniElements(pic?.shot)), pic?.crop);
  const named = perf.cleanControls(perf.mergeIcons(atspi, icons), 48);
  if (named.length) {
    controlCache = new Map(named.map((c, i) =>
      [perf.norm(c.label) + '#' + i, { ...c, at: Date.now() }]));
    text += (text ? '\n' : '') + 'Controls on screen (click_named by label):\n' +
      named.map((c) => '- ' + (c.role ? c.role + ' ' : '') + '"' + c.label +
        '" (' + c.x + ',' + c.y + ')').join('\n');
  }
  // Rich exact controls: skip the picture (faster turn, like Windows/Mac).
  // Local vision model passes shot:true and always gets it.
  if (!opts.force && !opts.shot && named.length >= 6)
    return { text: text + '\n(look_again for the picture)', shot: null };
  return { text, shot: pic?.shot || null };
}
ipcMain.handle('observe', async (_, opts) => {
  try { return await observe(opts || {}); }
  catch { const p = await screenshot(true).catch(() => null); return { text: p?.note || '', shot: p?.shot || null }; }
});
ipcMain.handle('tool', async (_, name, args) => {
  try { return await tool(name, args || {}); }
  catch (e) { return 'error: ' + e.message; }
});
ipcMain.handle('shot', async () => (await screenshot(true))?.shot || null);
// Diff frame for the speaking/working stream: null when unchanged.
ipcMain.handle('frame', async () => {
  const p = await screenshot(false).catch(() => null);
  return p && p.shot ? { shot: p.shot, note: p.note || '' } : null;
});
ipcMain.handle('version', () => app.getVersion());
ipcMain.handle('openExternal', (_, url) => {
  if (/^https?:\/\//i.test(String(url || ''))) shell.openExternal(url);
});
// Gemini key encrypted at rest (DPAPI on Windows, keyring on Linux), never
// plaintext localStorage. No keyring -> 'plain:' file, mode 600, still out
// of the renderer's storage; it re-encrypts on the next save if one appears.
const keyFile = () => path.join(app.getPath('userData'), 'gemini-key.bin');
ipcMain.handle('key-get', () => {
  try {
    const buf = fs.readFileSync(keyFile());
    if (buf.subarray(0, 6).toString() === 'plain:') return buf.subarray(6).toString();
    return safeStorage.decryptString(buf);
  } catch { return ''; }
});
ipcMain.handle('key-set', (_, key) => {
  try {
    if (!key) { fs.rmSync(keyFile(), { force: true }); return true; }
    fs.mkdirSync(app.getPath('userData'), { recursive: true });
    const data = safeStorage.isEncryptionAvailable()
      ? safeStorage.encryptString(String(key)) : Buffer.from('plain:' + key);
    fs.writeFileSync(keyFile(), data, { mode: 0o600 });
    try { fs.chmodSync(keyFile(), 0o600); } catch {}
    return true;
  } catch { return false; }
});

// Anonymous counter toggle (shared/counter.js): off by default, ID created
// only on turn-on and deleted on turn-off, ping at most once a day and only
// when an endpoint is configured.
ipcMain.handle('counter-get', () => !!(counter && counter.enabled()));
ipcMain.handle('counter-set', (_, on) => {
  if (!counter) return false;
  const enabled = counter.setEnabled(!!on);
  if (enabled) counter.maybePing().catch(() => {});
  return enabled;
});

// Wake word, fail-soft (shared/wake.js): no model is bundled. If the user
// installed a local detector at ~/.local/bin/skyglide-wake (Vosk grammar
// keyword spotting recipe in docs/local-speech.md), spawn it while wake is
// on and disconnected; it prints "WAKE" per detection. Absent or crashed
// detector = wake-unavailable, never silent listening.
let wakeMod = null, wakeProc = null, wakeWanted = false;
try { wakeMod = sharedRequire('wake'); } catch {}
function stopWake() { const p = wakeProc; wakeProc = null; if (p) { try { p.kill(); } catch {} } }
function startWake() {
  if (wakeProc || connected || !wakeWanted) return;
  const bin = path.join(require('os').homedir(), '.local', 'bin', 'skyglide-wake');
  if (!wakeMod || !fs.existsSync(bin)) {
    wakeWanted = false;
    if (panel && !panel.isDestroyed()) panel.webContents.send('wake-unavailable');
    return;
  }
  // Identity-guarded handlers: a stopped detector's late exit used to
  // null the reference to its replacement, orphaning a live mic listener.
  const proc = spawn(bin, [], { stdio: ['ignore', 'pipe', 'ignore'] });
  wakeProc = proc;
  let buf = '';
  proc.stdout.on('data', (d) => {
    if (wakeProc !== proc || !wakeWanted || connected) return; // stale detector
    buf += d;
    if (buf.length > 4096) buf = buf.slice(-1024); // chatty detector, no newline
    const lines = buf.split('\n'); buf = lines.pop();
    if (lines.some((l) => wakeMod.isWakeLine(l)) && panel && !panel.isDestroyed()) {
      panel.show(); // like Windows: waking with the panel hidden looks dead
      panel.webContents.send('wake');
    }
  });
  const dead = () => {
    if (wakeProc !== proc) return; // we stopped/replaced it on purpose
    wakeProc = null;
    if (wakeWanted && !connected) {
      wakeWanted = false;
      if (panel && !panel.isDestroyed()) panel.webContents.send('wake-unavailable');
    }
  };
  proc.on('exit', dead);
  proc.on('error', dead);
}
ipcMain.on('wake', (_, on) => { wakeWanted = !!on; if (wakeWanted) startWake(); else stopWake(); });
ipcMain.on('state', (_, isConnected) => {
  connected = !!isConnected;
  // Esc stops from anywhere while Skyglide is active, like Mac; released
  // the moment it stops so Esc is never stolen while disconnected.
  try {
    if (connected && !globalShortcut.isRegistered('Escape'))
      globalShortcut.register('Escape', () => {
        if (panel && !panel.isDestroyed()) panel.webContents.send('stop');
      });
    if (!connected) globalShortcut.unregister('Escape');
  } catch {}
  if (connected) stopWake(); else { startWake(); releaseHeld(); } // mic is Gemini's while connected
  if (overlay && !overlay.isDestroyed()) {
    if (connected) { fitOverlay(); overlay.showInactive(); }
    overlay.webContents.send('stop-show', connected);
    if (!connected) overlay.setIgnoreMouseEvents(true, { forward: true });
  }
});
ipcMain.on('overlay-clickable', (_, on) => {
  if (overlay && !overlay.isDestroyed()) overlay.setIgnoreMouseEvents(!on, { forward: true });
});
ipcMain.on('release-held', () => releaseHeld());
ipcMain.on('stop', () => { if (panel && !panel.isDestroyed()) panel.webContents.send('stop'); });
ipcMain.on('quit', async () => { await releaseHeld(); app.quitting = true; app.quit(); });
ipcMain.on('type-box', () => toggleBar());

if (!app.requestSingleInstanceLock()) app.quit();
app.on('second-instance', () => { if (panel && !panel.isDestroyed()) { panel.show(); panel.focus(); } });
process.on('uncaughtException', (e) => {
  try { const log = path.join(app.getPath('userData'), 'launch.log');
    try { if (fs.statSync(log).size > 262144) fs.renameSync(log, log + '.old'); } catch {}
    fs.appendFileSync(log, new Date().toISOString() + ' ' + e.stack + '\n'); } catch {}
  try { dialog.showErrorBox('Skyglide hit a problem', String(e.message || e)); } catch {}
});
app.whenReady().then(() => {
  panel = new BrowserWindow({ width: 360, height: 740, frame: false, transparent: true, resizable: false, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  panel.loadFile(path.join(__dirname, 'panel.html'));
  panel.on('close', (e) => { if (!app.quitting) { e.preventDefault(); panel.hide(); } });
  const d = screen.getPrimaryDisplay().workArea;
  panel.setPosition(Math.max(d.x, d.x + d.width - 380), Math.max(d.y, d.y + d.height - 760));
  overlay = new BrowserWindow({ frame: false, transparent: true, alwaysOnTop: true, focusable: false, skipTaskbar: true, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  overlay.setIgnoreMouseEvents(true);
  overlay.loadFile(path.join(__dirname, 'overlay.html'));
  overlay.setAlwaysOnTop(true, 'screen-saver'); fitOverlay();
  overlay.on('close', (e) => { if (!app.quitting) { e.preventDefault(); overlay.hide(); } });
  bar = new BrowserWindow({ width: 600, height: 92, frame: false, transparent: true, resizable: false,
    alwaysOnTop: true, skipTaskbar: true, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  bar.loadFile(path.join(__dirname, 'commandbar.html'));
  bar.on('close', (e) => { if (!app.quitting) { e.preventDefault(); bar.hide(); } });
  panel.show();
  panel.focus();
  if (counter) { // daily ping if opted in; due-check inside, no-op otherwise
    counter.maybePing().catch(() => {});
    setInterval(() => counter.maybePing().catch(() => {}), 6 * 60 * 60 * 1000);
  }
  try {
    tray = new Tray(path.join(__dirname, 'icon.png'));
    tray.setToolTip('Skyglide');
    tray.on('click', () => { if (!panel || panel.isDestroyed()) return; panel.isVisible() ? panel.hide() : panel.show(); });
    tray.setContextMenu(Menu.buildFromTemplate([{ label: 'Show Skyglide', click: () => { if (panel && !panel.isDestroyed()) { panel.show(); panel.focus(); } } }, { label: 'Quit', click: () => { app.quitting = true; app.quit(); } }]));
  } catch {}
  try { globalShortcut.register('Alt+Shift+Space', toggleBar); } catch {}
  // Scheduled routines: check every 30 s, fire through the same command
  // path as the type box (confirm gate still applies inside the task).
  setInterval(() => {
    if (!schedules) return;
    for (const e of schedules.due(new Date())) {
      let steps = '';
      try {
        steps = JSON.parse(fs.readFileSync(
          path.join(app.getPath('home'), '.skyglide-memory.json'), 'utf8'))[e.name] || '';
      } catch {}
      // Routine deleted after scheduling: running an empty instruction
      // made the model improvise a task nobody asked for.
      if (typeof steps !== 'string' || !steps.trim()) continue;
      try {
        const { Notification } = require('electron');
        if (Notification.isSupported())
          new Notification({ title: 'Skyglide', body: 'Running scheduled routine "' + e.name + '"' }).show();
      } catch {}
      if (panel && !panel.isDestroyed()) {
        panel.show();
        panel.webContents.send('command',
          'Run my saved routine "' + e.name + '" now: ' + steps);
      }
    }
  }, 30000);
});
function toggleBar() {
  if (!bar || bar.isDestroyed()) return;
  if (bar.isVisible()) { bar.hide(); return; }
  const d = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
  const w = Math.min(600, Math.max(280, d.width - 16));
  bar.setSize(w, 92);
  bar.setPosition(d.x + Math.max(0, Math.round((d.width - w) / 2)),
    d.y + Math.max(0, d.height - 150));
  bar.show(); bar.focus();
  bar.webContents.send('focus');
}
ipcMain.on('hide-bar', () => { if (bar && !bar.isDestroyed()) bar.hide(); });
ipcMain.on('command', (_, text) => {
  if (bar && !bar.isDestroyed()) bar.hide();
  // Empty/non-string commands made the model improvise a task nobody asked for.
  if (typeof text !== 'string' || !text.trim()) return;
  if (panel && !panel.isDestroyed())
    panel.webContents.send('command', text.trim().slice(0, 20000));
});
ipcMain.on('panel-fit', (_, h) => {
  if (!panel || panel.isDestroyed()) return;
  const wa = screen.getDisplayMatching(panel.getBounds()).workArea;
  const height = Math.max(400, Math.min(Math.round(h) || 740, wa.height));
  const b = panel.getBounds(); // fit height only; a dragged panel stays put
  panel.setSize(360, height);
  panel.setPosition(Math.min(Math.max(b.x, wa.x), wa.x + Math.max(0, wa.width - 360)),
    Math.min(Math.max(b.y, wa.y), wa.y + Math.max(0, wa.height - height)));
});
ipcMain.on('speed', (_, mode) => {
  speedSide = 768; // diff frames + exact elements; look_region zooms
});
ipcMain.on('cursor-color', (_, name) => {
  if (overlay && !overlay.isDestroyed()) overlay.webContents.send('cursor-color', String(name));
});
ipcMain.on('caption', (_, text) => {
  if (!overlay || overlay.isDestroyed()) return;
  if (!String(text ?? '').trim()) { overlay.webContents.send('caption', ''); return; }
  fitOverlay(); overlay.showInactive();
  overlay.webContents.send('caption', String(text));
  armOverlayHide(12000);
});
ipcMain.on('speaking', (_, level) => {
  if (!overlay || overlay.isDestroyed()) return;
  const lv = Number.isFinite(level) ? Math.max(0, Math.min(1, level)) : 0;
  if (lv > 0) { fitOverlay(); overlay.showInactive(); clearTimeout(overlayTimer); }
  else armOverlayHide(2500); // quiet: overlay must not stay up forever
  overlay.webContents.send('speaking', lv);
});
app.on('window-all-closed', () => {});
// Tray/menu quit bypassed the panel Quit button's releaseHeld: a held
// key/mouse stayed stuck down after the app was gone.
let quitReleased = false;
app.on('before-quit', (e) => {
  stopWake(); // detector must not keep the mic after quit
  if (!quitReleased && (heldKeys.size || heldMouse)) {
    e.preventDefault();
    releaseHeld().finally(() => { quitReleased = true; app.quit(); });
  }
});
