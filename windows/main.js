// Skyglide for Windows: same voice agent, same tools, Windows input via PowerShell.
const { app, BrowserWindow, Tray, Menu, ipcMain, desktopCapturer, screen, globalShortcut, shell, clipboard, dialog, safeStorage } = require('electron');
const { spawn } = require('child_process');
const path = require('path'); const fs = require('fs');
const { createPs } = require('./ps');
const os = require('os');
const { isNewer, pickWindowsAsset, updateScript } = require('./util');
// Shared modules live in ../shared in the repo and ./shared inside
// the packaged app (electron-builder files mapping); try both.
const sharedRequire = (name) => {
  try { return require('./shared/' + name); }
  catch { return require('../shared/' + name); }
};
const perf = sharedRequire('perf'); // speed+accuracy core, bench/tasks.js
const { MiniWS } = sharedRequire('miniws'); // Electron main has no global WebSocket
const cdpRun = sharedRequire('cdp').createCdp(MiniWS);
// History/undo/schedules/region/demo are shared with Linux; if packaging
// ever drops them the app still runs, just without those tools.
let history = null, schedules = null, regionMod = null, demoMod = null, filesMod = null;
try {
  history = sharedRequire('history')
    .createHistory(path.join(os.homedir(), '.skyglide-history.json'));
  schedules = sharedRequire('schedule')
    .createSchedules(path.join(os.homedir(), '.skyglide-schedules.json'));
  regionMod = sharedRequire('region');
  demoMod = sharedRequire('demo');
  filesMod = sharedRequire('files');
} catch {}
let pendingRegion = null;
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
    file: path.join(os.homedir(), '.skyglide-counter.json'),
    platform: 'windows', arch: process.arch,
    appVersion: app.getVersion(), osVersion: os.release(),
  });
} catch {}
const sleepMs = (ms) => new Promise((r) => setTimeout(r, ms));

let panel, overlay, tray, bar, overlayTimer;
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

// Paid once per PowerShell process, not once per click.
const INIT = `
Add-Type @"
using System; using System.Runtime.InteropServices;
public class Dpi { [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr c); }
"@
try { [void][Dpi]::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch {}
Add-Type @"
using System; using System.Runtime.InteropServices;
public class In {
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint f,int x,int y,uint d,IntPtr e);
 [DllImport("user32.dll")] public static extern void keybd_event(byte k,byte s,uint f,IntPtr e);
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 public delegate bool EnumProc(IntPtr h, IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr h);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int ht, uint flags);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
}
"@
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$ErrorActionPreference = 'Stop'
`;
const ps = createPs(INIT);
const VK = { enter: 13, tab: 9, escape: 27, backspace: 8, delete: 46, space: 32, up: 38, down: 40, left: 37, right: 39,
  home: 36, end: 35, pageup: 33, pagedown: 34, page_up: 33, page_down: 34,
  pgdn: 34, pgup: 33, del: 46, ins: 45, spacebar: 32, space_bar: 32,
  forward_delete: 46, forwarddelete: 46, back_space: 8,
  caps_lock: 20, capslock: 20,
  arrow_up: 38, arrow_down: 40, arrow_left: 37, arrow_right: 39,
  insert: 45, ctrl: 17, alt: 18, shift: 16, win: 91, cmd: 91,
  super: 91, meta: 91, command: 91, option: 18, opt: 18,
  esc: 27, return: 13, control: 17,
  minus: 189, equal: 187, equals: 187, comma: 188, period: 190, slash: 191,
  semicolon: 186, apostrophe: 222, grave: 192, backslash: 220,
  bracketleft: 219, bracketright: 221,
  '-': 189, '=': 187, ',': 188, '.': 190, '/': 191, ';': 186, "'": 222,
  '`': 192, '\\': 220, '[': 219, ']': 221,
  printscreen: 44, print_screen: 44, sysrq: 44, numlock: 144, num_lock: 144,
  scrolllock: 145, scroll_lock: 145, pause: 19, break: 19, menu: 93,
  // Media spellings system_key accepts, via press_key/hotkey too.
  volume_up: 175, volumeup: 175, vol_up: 175, volume_down: 174,
  volumedown: 174, vol_down: 174, mute: 173, play_pause: 179,
  playpause: 179, play: 179, next_track: 176, nexttrack: 176,
  previous_track: 177, prev_track: 177, previoustrack: 177,
  numpad_decimal: 110, numpad_enter: 13, numpad_plus: 107,
  numpad_minus: 109, numpad_multiply: 106, numpad_divide: 111,
  kp_add: 107, kp_plus: 107, numpad_add: 107, kp_subtract: 109,
  kp_minus: 109, numpad_subtract: 109, kp_multiply: 106,
  kp_divide: 111, kp_decimal: 110, kp_enter: 13, kp_equal: 187,
  numpad_equal: 187, volume_mute: 173, media_play: 179,
  media_stop: 178, media_next: 176, media_previous: 177,
  media_prev: 177, media_pause: 179, stop_media: 178,
  browser_back: 166, browser_forward: 167, browser_refresh: 168,
  browser_search: 170, browser_home: 172, browser_stop: 169,
  browser_favorites: 171, mic_mute: 173, backtick: 192,
  f1: 112, f2: 113, f3: 114, f4: 115, f5: 116, f6: 117, f7: 118, f8: 119, f9: 120, f10: 121, f11: 122, f12: 123 };
for (let i = 13; i <= 24; i++) VK['f' + i] = 111 + i; // VK_F13=124, macro pads
for (let i = 0; i <= 9; i++)
  VK['numpad' + i] = VK['numpad_' + i] = VK['kp_' + i] = VK['kp' + i] = 96 + i;
// "media_play_pause" / sided modifiers (VK_LCONTROL etc).
VK.media_play_pause = 179;
VK.left_ctrl = 162; VK.right_ctrl = 163;
VK.left_shift = 160; VK.right_shift = 161;
VK.left_alt = 164; VK.right_alt = 165;
VK.left_super = 91; VK.right_super = 92;
VK.altgr = 165; VK.left_option = 164; VK.right_option = 165;
VK.left_command = 91; VK.right_command = 92;
VK.left_win = 91; VK.right_win = 92;
VK.left_meta = 91; VK.right_meta = 92;
VK.left_control = 162; VK.right_control = 163;
VK.context_menu = 93; VK.apps = 93;
VK.calculator = 183; VK.mail = 180; VK.browser = 172;
VK.search_key = 170; VK.favorites = 171; VK.sleep = 95;
VK.numpad_period = 110; VK.kp_period = 110;
// "prtsc" / "caps" / "lshift" / "shift_left" / "alt_gr" spellings.
for (const [a, b] of [['prtsc', 'printscreen'], ['prt_sc', 'printscreen'],
  ['print_scr', 'printscreen'], ['caps', 'caps_lock'],
  ['shift_left', 'left_shift'], ['shift_right', 'right_shift'],
  ['ctrl_left', 'left_ctrl'], ['ctrl_right', 'right_ctrl'],
  ['alt_left', 'left_alt'], ['alt_right', 'right_alt'],
  ['super_left', 'left_super'], ['super_right', 'right_super'],
  ['win_left', 'left_win'], ['win_right', 'right_win'],
  ['meta_left', 'left_meta'], ['meta_right', 'right_meta'],
  ['command_left', 'left_command'], ['command_right', 'right_command'],
  ['option_left', 'left_option'], ['option_right', 'right_option'],
  ['control_left', 'left_control'], ['control_right', 'right_control'],
  ['lshift', 'left_shift'], ['rshift', 'right_shift'],
  ['lctrl', 'left_ctrl'], ['rctrl', 'right_ctrl'],
  ['lalt', 'left_alt'], ['ralt', 'right_alt'],
  ['lsuper', 'left_super'], ['rsuper', 'right_super'],
  ['lwin', 'left_win'], ['rwin', 'right_win'],
  ['alt_gr', 'altgr'], ['iso_level3_shift', 'altgr']])
  VK[a] = VK[b];

// Real VK codes only (VK_ZOOM/HELP/PRINT/BROWSER_*/LAUNCH_*):
// keys with no VK stay unknown here, like brightness already did.
VK.zoom_in = 251;
VK.search = 170;
VK.help = 47;
VK.print = 42;
VK.screenshot = 44;
VK.suspend = 95;
VK.bookmarks = 171;
VK.home_page = 172;
VK.back = 166;
VK.forward = 167;
VK.refresh = 168;
VK.stop = 169;
VK.media = 181;
const esc = (s) => String(s).replace(/'/g, "''");
// A PowerShell error comes back as "error: ..." and is shown to the model as-is,
// so it retries a different way instead of believing a click that never happened.
const done = (r, ok) => (r.startsWith('error:') ? r : ok);
// "ctrl++" is ctrl+plus (shift+equal); "ctrl+" is a typo, not ctrl alone.
function vkKeys(text) {
  const t = String(text || '').trim().toLowerCase();
  // "page down" / "arrow left" (Mac strips spaces; Linux parity).
  const SYMBOL_NAMES = { underscore: '_', tilde: '~', pipe: '|', colon: ':',
    quote: '"', double_quote: '"', doublequote: '"', single_quote: "'",
    less: '<', greater: '>', question: '?', exclaim: '!', exclamation: '!',
    at: '@', hash: '#', pound: '#', dollar: '$', percent: '%', caret: '^',
    ampersand: '&', asterisk: '*', star: '*', left_paren: '(', open_paren: '(',
    right_paren: ')', close_paren: ')', left_brace: '{', right_brace: '}',
    left_bracket: '[', right_bracket: ']', dot: '.', full_stop: '.',
    hyphen: '-', dash: '-' };
  const names = t.split('+').map((k) => { k = k.trim();
    const n = k.length > 1 ? k.replace(/[\s-]+/g, '_') : k;
    return SYMBOL_NAMES[n] || n; });
  if (t === '+' || t.endsWith('++')) names.splice(names.length - 2, 2, 'plus');
  // plus/shifted symbols expand to shift+base (US layout, Mac/Linux
  // parity): "ctrl+!" was an unknown key, "ctrl+shift+!" too. Shift
  // already present is not added twice (duplicate check below).
  const SHIFTED = { '!': '1', '@': '2', '#': '3', '$': '4', '%': '5', '^': '6',
    '&': '7', '*': '8', '(': '9', ')': '0', '_': '-', '{': '[', '}': ']',
    '|': '\\', ':': ';', '"': "'", '<': ',', '>': '.', '?': '/', '~': '`' };
  const baseVk = (k) => VK[k] || k.toUpperCase().charCodeAt(0); // digits have no VK entry
  const keys = names.flatMap((k) => k === 'plus' || SHIFTED[k]
    ? (names.includes('shift') ? [baseVk(SHIFTED[k] || '=')]
      : [16, baseVk(SHIFTED[k] || '=')])
    : [VK[k] || (k.length === 1 && /[a-z0-9]/.test(k) ? k.toUpperCase().charCodeAt(0) : null)]);
  if (!keys.length || keys.includes(null)) return null;
  // "a+b" / "ctrl+ctrl+c" are typos, not combos (Linux/Mac reject too).
  if (keys.filter((k) => ![16, 17, 18, 91, 92, 160, 161, 162, 163, 164, 165].includes(k)).length > 1) return null;
  if (new Set(keys).size !== keys.length) return null;
  return keys;
}

// The navy logo pointer on screen while Skyglide works, like Mac, with the
// speaking bars beside it. Overlay hides itself after a few quiet seconds.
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
// Electron bounds/cursor are DIP; SetCursorPos and UIA speak physical
// pixels. At 125/150% scaling the old code clicked DIP numbers as pixels
// and landed short (or on the wrong monitor with negative origins).
// dipToScreenPoint converts per-display, mixed-DPI included.
function physPoint(nx, ny) {
  const d = activeDisplay().bounds;
  const dip = { x: perf.toPx(nx, d.x, d.width) ?? d.x, y: perf.toPx(ny, d.y, d.height) ?? d.y };
  try { return screen.dipToScreenPoint(dip); } catch { return dip; }
}
function cursorPhys() {
  const dip = screen.getCursorScreenPoint();
  try { return screen.dipToScreenPoint(dip); } catch { return dip; }
}
const glideFast = () => speedSide === 896;
// One PowerShell call glides through every step (8ms apart, easeOutCubic,
// exact final point) so the click fires on arrival with no sleep after.
function glidePs(to, extraMs, from) {
  // Drag's second glide starts at the grab point, not wherever the cursor
  // was before the first glide ran inside the same PowerShell call.
  const steps = perf.glideSteps(from || cursorPhys(), to, glideFast(), extraMs || 0);
  return steps.map((st, i) => `[void][In]::SetCursorPos(${st.x},${st.y});` +
    (i < steps.length - 1 ? `[Threading.Thread]::Sleep(${Math.max(1, steps[i + 1].atMs - st.atMs)});` : '')).join(' ');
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
    if (name === 'type' && !a.clear_first) {
      const win = await ps('[In]::GetForegroundWindow().ToInt64()');
      return { window: win && !win.startsWith('error:') ? win.trim() : null };
    }
    if (name === 'type' && a.clear_first) {
      const saved = clipboard.readText();
      // Sentinel: copy failure must not capture the old clipboard as the
      // field text (undo would paste it into the field). See Linux.
      const sentinel = 'skyglide-capture-' + Date.now();
      clipboard.writeText(sentinel);
      if (a.x != null && a.y != null) await toolInner('click', { x: a.x, y: a.y });
      await toolInner('hotkey', { keys: 'ctrl+a' }); await sleepMs(60);
      await toolInner('hotkey', { keys: 'ctrl+c' }); await sleepMs(60);
      const fieldText = clipboard.readText();
      clipboard.writeText(saved);
      return fieldText === sentinel ? {} : { fieldText };
    }
  } catch {}
  return {};
}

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
        const win = await ps('[In]::GetForegroundWindow().ToInt64()');
        if (win && !win.startsWith('error:') && win.trim() !== u.window)
          return 'error: focus moved to another window — click back into the field and ask again';
      }
      const n = Math.min(10000, u.count);
      const r = await ps(`1..${n} | % { [In]::keybd_event(8,0,0,0); [In]::keybd_event(8,0,2,0) }`);
      return r.startsWith('error:') ? r : 'typed text deleted';
    }
    case 'restore_text': {
      const saved = clipboard.readText();
      clipboard.writeText(u.text);
      await toolInner('hotkey', { keys: 'ctrl+a' }); await sleepMs(60);
      const r = await toolInner('hotkey', { keys: 'ctrl+v' }); await sleepMs(60);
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
        fs.renameSync(from, to); return 'moved back to ' + to;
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
      (n, args) => toolInner(n, args), sleepMs,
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
  if (!keys.length && !mouse) return;
  const script = keys.map((k) => `[In]::keybd_event(${k},0,2,0);`).join('') +
    (mouse ? '[In]::mouse_event(4,0,0,0,0);' : '');
  try { await ps(script); } catch {}
}
async function toolInner(name, a) {
  // Missing coords used to click the top-left corner and report success.
  const needXY = ['click','double_click','triple_click','right_click','middle_click','move','drag_and_drop','highlight','write'];
  if (needXY.includes(name) && (!Number.isFinite(a.x) || !Number.isFinite(a.y)))
    return 'error: ' + name + ' needs x and y (0-999) — look_again first';
  if (name === 'drag_and_drop' && (!Number.isFinite(a.destination_x) || !Number.isFinite(a.destination_y)))
    return 'error: drag_and_drop needs destination_x and destination_y';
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
    showCursor(a.x, a.y, glideMsTo(target));
  // Glide to the exact centre, then click on arrival: no pre-click sleep.
  // Sleep between clicks, not after the last one.
  const clickAt = (pt, btn, clicks) => ps(glidePs(pt) +    `1..${clicks} | % { [In]::mouse_event(${btn[0]},0,0,0,0); Start-Sleep -m 5; [In]::mouse_event(${btn[1]},0,0,0,0); if ($_ -lt ${clicks}) { Start-Sleep -m 10 } }`);
  switch (name) {
    case 'click': case 'double_click': case 'triple_click': case 'right_click': case 'middle_click': {
      const btn = name === 'right_click' ? [8, 16] : name === 'middle_click' ? [32, 64] : [2, 4];
      const clicks = name === 'double_click' ? 2 : name === 'triple_click' ? 3 : 1;
      return done(await clickAt(target, btn, clicks), 'clicked');
    }
    case 'click_named': {
      const m = perf.matchControl([...controlCache.values()], a.label || '');
      if (m.error) return m.error;
      const c = m.control;
      const pt = physPoint(c.x, c.y);
      showCursor(c.x, c.y, glideMsTo(pt));
      return done(await clickAt(pt, [2, 4], 1), 'clicked ' + c.label);
    }
    case 'move':
      return done(await ps(glidePs(target)), 'moved');
    case 'drag_and_drop':
      // Glide in, brief grab pause, slower held glide, release on arrival.
      return done(await ps(glidePs(target) + 'Start-Sleep -m 30; [In]::mouse_event(2,0,0,0,0); Start-Sleep -m 30; ' +
        glidePs(physPoint(a.destination_x, a.destination_y), 120, target) + '[In]::mouse_event(4,0,0,0,0)'), 'dragged');
    case 'type': {
      // Clipboard paste: exact text, no SendKeys escaping bugs. The user's own
      // clipboard is put back afterwards. Click + paste in ONE PowerShell
      // call: two round-trips paid the marker wait twice per typed field.
      const saved = clipboard.readText();
      const keys = (a.clear_first ? '^a' : '') + '^v' + (a.press_enter ? '{ENTER}' : '');
      const click = a.x != null && a.y != null
        ? glidePs(target) +
          '[In]::mouse_event(2,0,0,0,0); Start-Sleep -m 5; [In]::mouse_event(4,0,0,0,0); Start-Sleep -m 30; '
        : '';
      const r = await ps(click + `Set-Clipboard -Value '${esc(a.text ?? '')}'; Start-Sleep -m 15; ` +
        `[System.Windows.Forms.SendKeys]::SendWait('${keys}')`);
      setTimeout(() => { if (clipboard.readText() === String(a.text ?? '')) clipboard.writeText(saved); }, 500);
      return done(r, 'typed');
    }
    case 'hotkey': case 'press_key': {
      const names = String(a.keys || a.key || '').toLowerCase().split('+')
        .map((k) => k.trim()).filter(Boolean);
      // "ctrl++" is ctrl+plus, not modifiers alone (Linux parity).
      if (!String(a.keys || a.key || '').trim().endsWith('++') &&
          names.length && names.every((k) =>
          ['ctrl','control','alt','shift','win','cmd','super','meta','command','option','opt',
           'left_alt','right_alt','left_ctrl','right_ctrl','left_shift','right_shift',
           'left_super','right_super','altgr','left_option','right_option',
           'left_command','right_command','left_win','right_win','left_meta',
           'right_meta','left_control','right_control','lshift','rshift','lctrl','rctrl',
           'lalt','ralt','lsuper','rsuper','lwin','rwin','alt_gr','shift_left','shift_right',
           'ctrl_left','ctrl_right','alt_left','alt_right','super_left','super_right'].includes(k)))
        return 'error: "' + (a.keys || a.key) + '" is only modifiers — add a key, or use key_down to hold them';
      const keys = vkKeys(a.keys || a.key);
      if (!keys) return 'error: unknown key in "' + (a.keys || a.key) + '"';
      const times = Math.min(50, Math.max(1, Math.round(Number(a.times)) || 1));
      const once = keys.map((k) => `[In]::keybd_event(${k},0,0,0);`).join('') +
        [...keys].reverse().map((k) => `[In]::keybd_event(${k},0,2,0);`).join('');
      return done(await ps(`1..${times} | % { ${once} if ($_ -lt ${times}) { Start-Sleep -m 12 } }`), 'pressed');
    }
    case 'scroll': {
      const dir = String(a.direction || 'down').toLowerCase();
      if (!['up','down','left','right'].includes(dir))
        return 'error: scroll direction must be up/down/left/right, not "' + a.direction + '"';
      // amount is points like on Mac (~500 = half a screen), not wheel notches:
      // the old (amount * 120) sent a 500-point scroll 60,000 wheel units.
      const amount = Math.min(5000, Math.max(20, Number(a.amount) || 500));
      const horiz = dir === 'left' || dir === 'right';
      const sign = dir === 'up' || dir === 'right' ? 1 : -1;
      return done(await ps(glidePs(target || physPoint(500, 500)) +
        `[In]::mouse_event(${horiz ? 4096 : 2048},0,0,${sign * amount},0)`), 'scrolled');
    }
    case 'tile_windows': {
      const r = await ps(tileScript(String(a.layout || 'quadrants').toLowerCase().replace(/[\s-]+/g, '_'), String(a.app || ''), activeDisplay().workArea));
      return r.startsWith('error:') ? r : (r || 'tiled');
    }
    case 'open_app': {
      const name = String(a.name || '').trim();
      if (!name) return 'error: no app name given';
      // Start-Process would happily launch shutdown.exe: not an app.
      if (/^(shutdown|restart|logoff|rundll32|mshta|wscript|cscript|regsvr32|powershell|pwsh|cmd|conhost|format|diskpart|bcdedit|taskkill|reg|sc|net)(\.exe)?$/i.test(name))
        return 'error: "' + name + '" is a system command, not an app — ask the user to do that themselves';
      // A path/script is not an app name (Start-Process would run it):
      // exe name or Start-menu app only, like Mac .app-only.
      if (/[\\/]/.test(name) || /\.(bat|cmd|ps1|vbs|js|msi|scr|com)$/i.test(name))
        return 'error: open_app takes an app name, not a path or script';
      const alias = { 'google chrome': 'chrome', edge: 'msedge', 'microsoft edge': 'msedge',
        word: 'winword', powerpoint: 'powerpnt', 'file explorer': 'explorer',
        vscode: 'code', 'visual studio code': 'code', excel: 'excel',
        outlook: 'outlook', calculator: 'calc', settings: 'ms-settings:',
        'microsoft teams': 'ms-teams', teams: 'ms-teams',
        'windows terminal': 'wt', terminal: 'wt', paint: 'mspaint',
        'task manager': 'taskmgr', 'control panel': 'control' }[name.toLowerCase()] || name;
      // Store apps (Spotify, WhatsApp) are not on PATH or in App Paths,
      // so Start-Process by name fails where Mac opens by name. Fall back
      // to the Start menu's app list, shortest (closest) name first.
      const r = await ps(
        `try { Start-Process '${esc(alias)}' } catch { ` +
        `$a = Get-StartApps | Where-Object { $_.Name.IndexOf('${esc(name)}', ` +
        `[StringComparison]::OrdinalIgnoreCase) -ge 0 } | ` +
        `Sort-Object { $_.Name.Length } | Select-Object -First 1; ` +
        `if ($a) { Start-Process ('shell:AppsFolder\\' + $a.AppID) } else { throw } }`);
      return r.startsWith('error:')
        ? 'error: could not open "' + name + '" — try its exe name, or navigate for web apps'
        : 'opening ' + name;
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
      const vk = name === 'go_back' ? 37 : 39; // alt+left / alt+right
      return done(await ps(`[In]::keybd_event(18,0,0,0); [In]::keybd_event(${vk},0,0,0); ` +
        `[In]::keybd_event(${vk},0,2,0); [In]::keybd_event(18,0,2,0)`), name === 'go_back' ? 'went back' : 'went forward');
    }
    case 'show_desktop':
      return done(await ps('[In]::keybd_event(91,0,0,0); [In]::keybd_event(68,0,0,0); ' +
        '[In]::keybd_event(68,0,2,0); [In]::keybd_event(91,0,2,0)'), 'desktop showing');
    case 'system_key': {
      const vk = { volume_up: 175, volumeup: 175, vol_up: 175,
        volume_down: 174, volumedown: 174, vol_down: 174, mute: 173,
        play_pause: 179, playpause: 179, play: 179, pause_media: 179,
        next_track: 176, nexttrack: 176, previous_track: 177,
        previoustrack: 177, prev_track: 177 }[
        String(a.key || '').toLowerCase().replace(/[\s-]+/g, '_')];
      if (!vk) return 'error: "' + a.key + '" is not a Windows system key (brightness has no key here)';
      const times = Math.min(16, Math.max(1, Math.round(Number(a.times)) || 1));
      return done(await ps(`1..${times} | % { [In]::keybd_event(${vk},0,0,0); ` +
        `[In]::keybd_event(${vk},0,2,0); if ($_ -lt ${times}) { Start-Sleep -m 30 } }`), 'pressed ' + a.key);
    }
    case 'key_down': case 'key_up': {
      const keys = vkKeys(a.key);
      if (!keys) return 'error: unknown key "' + a.key + '"';
      const down = name === 'key_down';
      keys.forEach((k) => down ? heldKeys.add(k) : heldKeys.delete(k));
      const seq = (down ? keys : [...keys].reverse())
        .map((k) => `[In]::keybd_event(${k},0,${down ? 0 : 2},0);`).join('');
      return done(await ps(seq), down ? 'holding ' + a.key : 'released ' + a.key);
    }
    case 'mouse_down': case 'mouse_up': {
      const down = name === 'mouse_down'; heldMouse = down;
      const at = target ? glidePs(target, down ? 0 : 120) : '';
      return done(await ps(at + `[In]::mouse_event(${down ? 2 : 4},0,0,0,0)`),
        down ? 'mouse held' : 'mouse released');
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
      // Smart memory: find by meaning (word overlap), not exact name.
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
    case 'wait': await new Promise((r) => setTimeout(r, Math.min(10, Math.max(0.5, Number(a.seconds) || 1)) * 1000)); return 'waited';
    case 'list_files': return filesMod ? filesMod.list(a.path) : 'error: file tools unavailable';
    case 'find_files': return filesMod ? filesMod.find(a.name, a.path) : 'error: file tools unavailable';
    case 'move_file': return filesMod ? filesMod.move(a.from, a.to) : 'error: file tools unavailable';
    case 'make_folder': return filesMod ? filesMod.makeFolder(a.path) : 'error: file tools unavailable';
    case 'trash_file': {
      // Native Recycle Bin via Shell.Application; destination is not
      // reported back, so this one is recoverable there but not undoable.
      const target = filesMod ? filesMod.expand(a.path) : String(a.path || '');
      let targetExists = false;
      try { fs.lstatSync(target); targetExists = true; } catch {}
      if (!target || !targetExists) return 'error: no such file ' + target;
      // Shell delete bypassed the shared guard: trash "~" took the home folder.
      if (filesMod && filesMod.isProtected(target))
        return 'error: refusing to trash your home folder or the filesystem root';
      const r = await ps(`(New-Object -ComObject Shell.Application).NameSpace(0).ParseName('${esc(target)}').InvokeVerb('delete')`);
      return r.startsWith('error:') ? r : 'Moved ' + path.basename(target) + ' to Recycle Bin (recoverable)';
    }
    case 'read_file': return filesMod ? filesMod.read(a.path) : 'error: file tools unavailable';
    default: return 'error: unknown tool ' + name;
  }
}

// Split screen: tile an app's real windows into quadrants/halves/corners
// with SetWindowPos, like Mac. "Split Chrome into 4" needs this; dragging
// corners with the mouse is how the model used to give up.
function tileScript(layout, app, wa = { x: 0, y: 0, width: 1920, height: 1080 }) {
  // "left half of screen" / "top-left corner" (perf.js parity).
  layout = layout.replace(/_(of_)?(the_)?(screen|window|corner)$/, '');
  return `
$app = '${esc(app)}'; $layout = '${esc(layout)}'
$fgPid = 0
if ($app -eq '') { [In]::GetWindowThreadProcessId([In]::GetForegroundWindow(), [ref]$fgPid) | Out-Null }
$script:wins = @()
$cb = [In+EnumProc]{ param($h, $l)
  if ([In]::IsWindowVisible($h) -and [In]::GetWindowTextLength($h) -gt 0) {
    $wpid = 0; [In]::GetWindowThreadProcessId($h, [ref]$wpid) | Out-Null
    $p = Get-Process -Id $wpid -ErrorAction SilentlyContinue
    if ($p -and $p.ProcessName -ne 'Skyglide' -and (($app -ne '' -and $p.ProcessName -like "*$app*") -or ($app -eq '' -and $wpid -eq $fgPid))) {
      $script:wins += ,$h
    }
  }
  return $true }
[In]::EnumWindows($cb, [IntPtr]::Zero) | Out-Null
if ($script:wins.Count -eq 0) { Write-Output 'error: no windows found to tile'; return }
$wa = New-Object System.Drawing.Rectangle(${wa.x}, ${wa.y}, ${wa.width}, ${wa.height})
$hw = [int][Math]::Floor($wa.Width / 2); $hh = [int][Math]::Floor($wa.Height / 2)
$rw = $wa.Width - $hw; $rh = $wa.Height - $hh
$tw = [int][Math]::Floor($wa.Width / 3); $th = [int][Math]::Floor($wa.Height / 3)
$qw = [int][Math]::Floor($wa.Width / 4); $qh = [int][Math]::Floor($wa.Height / 4)
$tl = @($wa.X, $wa.Y, $hw, $hh); $tr = @(($wa.X + $hw), $wa.Y, $rw, $hh)
$bl = @($wa.X, ($wa.Y + $hh), $hw, $rh); $br = @(($wa.X + $hw), ($wa.Y + $hh), $rw, $rh)
$regions = switch ($layout) {
  { $_ -in 'quadrants','quarters','grid','2x2','grid_2x2','four_corners' } { @($tl, $tr, $bl, $br) }
  { $_ -in 'halves','split','side_by_side','2_columns','two_columns','vertical_halves','vertical_split','split_vertically','left_and_right' } { @( @($wa.X, $wa.Y, $hw, $wa.Height), @(($wa.X + $hw), $wa.Y, $rw, $wa.Height) ) }
  { $_ -in 'left','west','left_side','left_column','split_screen_left','half_screen_left','left_edge','full_height_left' } { @( @($wa.X, $wa.Y, $hw, $wa.Height) ) }
  { $_ -in 'right','east','right_side','right_column','split_screen_right','half_screen_right','right_edge','full_height_right' } { @( @(($wa.X + $hw), $wa.Y, $rw, $wa.Height) ) }
  { $_ -in 'top','north','upper','top_side','upper_half','top_edge','full_width_top' } { @( @($wa.X, $wa.Y, $wa.Width, $hh) ) }
  { $_ -in 'bottom','south','lower','bottom_side','lower_half','bottom_edge','full_width_bottom' } { @( @($wa.X, ($wa.Y + $hh), $wa.Width, $rh) ) }
  { $_ -in 'top_left','topleft','nw','north_west','northwest','quarter_screen_top_left' } { @($tl) }
  { $_ -in 'top_right','topright','ne','north_east','northeast','quarter_screen_top_right' } { @($tr) }
  { $_ -in 'bottom_left','bottomleft','sw','south_west','southwest','quarter_screen_bottom_left' } { @($bl) }
  { $_ -in 'bottom_right','bottomright','se','south_east','southeast','quarter_screen_bottom_right' } { @($br) }
  { $_ -in 'left_half','half_left' } { @( @($wa.X, $wa.Y, $hw, $wa.Height) ) }
  { $_ -in 'right_half','half_right' } { @( @(($wa.X + $hw), $wa.Y, $rw, $wa.Height) ) }
  { $_ -in 'top_half','half_top' } { @( @($wa.X, $wa.Y, $wa.Width, $hh) ) }
  { $_ -in 'bottom_half','half_bottom' } { @( @($wa.X, ($wa.Y + $hh), $wa.Width, $rh) ) }
  { $_ -in 'thirds','3_columns','three_columns','columns' } { @( @($wa.X, $wa.Y, $tw, $wa.Height), @(($wa.X + $tw), $wa.Y, $tw, $wa.Height), @(($wa.X + 2 * $tw), $wa.Y, ($wa.Width - 2 * $tw), $wa.Height) ) }
  { $_ -in 'left_third','third_left','left_1/3','first_third','left_one_third','leftmost_third','first_column','small_left' } { @( @($wa.X, $wa.Y, $tw, $wa.Height) ) }
  { $_ -in 'center_third','centre_third','third_center','center_1/3','centre_1/3','second_third','center_one_third','centre_one_third','second_column' } { @( @(($wa.X + $tw), $wa.Y, $tw, $wa.Height) ) }
  { $_ -in 'right_third','third_right','right_1/3','third_third','last_third','right_one_third','rightmost_third','third_column','small_right' } { @( @(($wa.X + 2 * $tw), $wa.Y, ($wa.Width - 2 * $tw), $wa.Height) ) }
  { $_ -in 'left_two_thirds','two_thirds_left','left_2/3','main_left','big_left' } { @( @($wa.X, $wa.Y, (2 * $tw), $wa.Height) ) }
  { $_ -in 'top_third','top_1/3','upper_third','first_row' } { @( @($wa.X, $wa.Y, $wa.Width, $th) ) }
  { $_ -in 'middle_third','middle_row','center_row','centre_row','second_row' } { @( @($wa.X, ($wa.Y + $th), $wa.Width, $th) ) }
  { $_ -in 'bottom_third','bottom_1/3','lower_third','third_row' } { @( @($wa.X, ($wa.Y + 2 * $th), $wa.Width, ($wa.Height - 2 * $th)) ) }
  { $_ -in 'top_two_thirds','top_2/3' } { @( @($wa.X, $wa.Y, $wa.Width, (2 * $th)) ) }
  { $_ -in 'bottom_two_thirds','bottom_2/3' } { @( @($wa.X, ($wa.Y + $th), $wa.Width, ($wa.Height - $th)) ) }
  { $_ -in 'center','centre','middle','centered','centred','center_half','middle_half','centre_half','center_50%','middle_50%','centre_50%','center_half_width','half_width_center' } { @( @(($wa.X + [int][Math]::Floor($hw / 2)), ($wa.Y + [int][Math]::Floor($hh / 2)), $hw, $hh) ) }
  { $_ -in 'upper_left','top_left_quarter' } { @($tl) }
  { $_ -in 'upper_right','top_right_quarter' } { @($tr) }
  { $_ -in 'lower_left','bottom_left_quarter' } { @($bl) }
  { $_ -in 'lower_right','bottom_right_quarter' } { @($br) }
  { $_ -in 'right_two_thirds','two_thirds_right','right_2/3','main_right','big_right' } { @( @(($wa.X + $tw), $wa.Y, ($wa.Width - $tw), $wa.Height) ) }
  { $_ -in 'left_quarter' } { @( @($wa.X, $wa.Y, $qw, $wa.Height) ) }
  { $_ -in 'right_quarter' } { @( @(($wa.X + $wa.Width - $qw), $wa.Y, $qw, $wa.Height) ) }
  { $_ -in 'top_quarter' } { @( @($wa.X, $wa.Y, $wa.Width, $qh) ) }
  { $_ -in 'bottom_quarter' } { @( @($wa.X, ($wa.Y + $wa.Height - $qh), $wa.Width, $qh) ) }
  { $_ -in 'left_three_quarters' } { @( @($wa.X, $wa.Y, ($wa.Width - $qw), $wa.Height) ) }
  { $_ -in 'right_three_quarters' } { @( @(($wa.X + $qw), $wa.Y, ($wa.Width - $qw), $wa.Height) ) }
  { $_ -in 'top_three_quarters' } { @( @($wa.X, $wa.Y, $wa.Width, ($wa.Height - $qh)) ) }
  { $_ -in 'bottom_three_quarters' } { @( @($wa.X, ($wa.Y + $qh), $wa.Width, ($wa.Height - $qh)) ) }
  { $_ -match '^(left|right)_(\d{1,3})(%|_percent)$' -or $_ -match '^(\d{1,3})(%|_percent)_(left|right)$' } { $side = if ($Matches[1] -match '^\d') { $p = [int]$Matches[1]; $Matches[3] } else { $p = [int]$Matches[2]; $Matches[1] }; if ($p -lt 1 -or $p -gt 99) { @() } else { $w = [int][Math]::Floor($wa.Width * $p / 100); if ($side -eq 'left') { @( @($wa.X, $wa.Y, $w, $wa.Height) ) } else { @( @(($wa.X + $wa.Width - $w), $wa.Y, $w, $wa.Height) ) } } }
  { $_ -match '^(top|bottom)_(\d{1,3})(%|_percent)$' -or $_ -match '^(\d{1,3})(%|_percent)_(top|bottom)$' } { $side = if ($Matches[1] -match '^\d') { $p = [int]$Matches[1]; $Matches[3] } else { $p = [int]$Matches[2]; $Matches[1] }; if ($p -lt 1 -or $p -gt 99) { @() } else { $h = [int][Math]::Floor($wa.Height * $p / 100); if ($side -eq 'top') { @( @($wa.X, $wa.Y, $wa.Width, $h) ) } else { @( @($wa.X, ($wa.Y + $wa.Height - $h), $wa.Width, $h) ) } } }
  { $_ -match '^(left|right)_(\d)/(\d)$' } { $n = [int]$Matches[2]; $d = [int]$Matches[3]; if ($d -eq 0 -or $n -lt 1 -or $n -ge $d) { @() } else { $w = [int][Math]::Floor($wa.Width * $n / $d); if ($Matches[1] -eq 'left') { @( @($wa.X, $wa.Y, $w, $wa.Height) ) } else { @( @(($wa.X + $wa.Width - $w), $wa.Y, $w, $wa.Height) ) } } }
  { $_ -match '^(top|bottom)_(\d)/(\d)$' } { $n = [int]$Matches[2]; $d = [int]$Matches[3]; if ($d -eq 0 -or $n -lt 1 -or $n -ge $d) { @() } else { $h = [int][Math]::Floor($wa.Height * $n / $d); if ($Matches[1] -eq 'top') { @( @($wa.X, $wa.Y, $wa.Width, $h) ) } else { @( @($wa.X, ($wa.Y + $wa.Height - $h), $wa.Width, $h) ) } } }
  { $_ -in 'rows','2_rows','two_rows','stacked','horizontal_halves','horizontal_split','split_horizontally','top_and_bottom' } { @( @($wa.X, $wa.Y, $wa.Width, $hh), @(($wa.X), ($wa.Y + $hh), $wa.Width, $rh) ) }
  { $_ -in 'top_center','top_centre','top_middle' } { @( @(($wa.X + [int][Math]::Floor($hw / 2)), $wa.Y, $hw, $hh) ) }
  { $_ -in 'bottom_center','bottom_centre','bottom_middle' } { @( @(($wa.X + [int][Math]::Floor($hw / 2)), ($wa.Y + $hh), $hw, $hh) ) }
  { $_ -in 'left_center','left_centre','left_middle' } { @( @($wa.X, ($wa.Y + [int][Math]::Floor($hh / 2)), $hw, $hh) ) }
  { $_ -in 'right_center','right_centre','right_middle' } { @( @(($wa.X + $hw), ($wa.Y + [int][Math]::Floor($hh / 2)), $rw, $hh) ) }
  { $_ -in 'full','maximize','maximise','maximized','fullscreen','full_screen','entire_screen','whole_screen','whole','entire','whole_window','entire_window','full_window','maximize_window','maximise_window' } { @( @($wa.X, $wa.Y, $wa.Width, $wa.Height) ) }
  { $_ -in 'pip','picture_in_picture','small_corner','bottom_right_small' } { @( @(($wa.X + $wa.Width - $qw), ($wa.Y + $wa.Height - $qh), $qw, $qh) ) }
  { $_ -match '^(\d)/(\d)_(left|right)$' } { $n = [int]$Matches[1]; $d = [int]$Matches[2]; if ($d -eq 0 -or $n -lt 1 -or $n -ge $d) { @() } else { $w = [int][Math]::Floor($wa.Width * $n / $d); if ($Matches[3] -eq 'left') { @( @($wa.X, $wa.Y, $w, $wa.Height) ) } else { @( @(($wa.X + $wa.Width - $w), $wa.Y, $w, $wa.Height) ) } } }
  { $_ -match '^(\d)/(\d)_(top|bottom)$' } { $n = [int]$Matches[1]; $d = [int]$Matches[2]; if ($d -eq 0 -or $n -lt 1 -or $n -ge $d) { @() } else { $h = [int][Math]::Floor($wa.Height * $n / $d); if ($Matches[3] -eq 'top') { @( @($wa.X, $wa.Y, $wa.Width, $h) ) } else { @( @($wa.X, ($wa.Y + $wa.Height - $h), $wa.Width, $h) ) } } }
  default { @() }
}
if ($regions.Count -eq 0) { Write-Output "error: unknown layout $layout"; return }
$n = [Math]::Min($script:wins.Count, $regions.Count)
for ($i = 0; $i -lt $n; $i++) {
  $r = $regions[$i]
  [In]::ShowWindow($script:wins[$i], 9) | Out-Null
  [In]::SetWindowPos($script:wins[$i], [IntPtr]::Zero, $r[0], $r[1], $r[2], $r[3], 0x0040) | Out-Null
}
if ($n -lt $regions.Count) {
  Write-Output "partial: tiled $n window(s) into $layout; $($regions.Count - $n) more window(s) needed - open them (ctrl+n, or copy a tab address into a new window) and tile again"
} else {
  Write-Output "tiled $n window(s): $layout"
}`;
}

// Chrome DevTools Protocol, same as Mac.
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
  const list = async () => { try { return await (await fetch('http://127.0.0.1:9222/json/list', { signal: AbortSignal.timeout(1500) })).json(); } catch { return null; } };
  if (!browser.cache) browser.cache = perf.cdpTargetCache(list);
  let targets = await browser.cache.get();
  if (!targets) {
    const roots = [process.env.ProgramFiles, process.env['ProgramFiles(x86)'], process.env.LOCALAPPDATA].filter(Boolean);
    const exe = roots.flatMap((r) => [
      path.join(r, 'Google', 'Chrome', 'Application', 'chrome.exe'),
      path.join(r, 'Microsoft', 'Edge', 'Application', 'msedge.exe'),
    ]).find((f) => fs.existsSync(f)) || 'chrome';
    let spawnFailed = false;
    spawn(exe, ['--remote-debugging-port=9222',
      '--user-data-dir=' + path.join(app.getPath('home'), '.skyglide-chrome'), '--no-first-run',
      '--no-default-browser-check', 'about:blank'],
      { detached: true, windowsHide: true }).on('error', () => { spawnFailed = true; });
    for (let i = 0; i < 100 && !targets && !spawnFailed; i++) { await new Promise((r) => setTimeout(r, 100)); browser.cache.invalidate(); targets = await browser.cache.get(); }
    if (spawnFailed && !targets) return 'error: Chrome or Edge not found on this PC';
  }
  let page = (Array.isArray(targets) ? targets : []).find((t) => t.type === 'page' &&
    !/^(devtools|chrome-extension|chrome):/.test(t.url || ''));
  if (!page && Array.isArray(targets)) { // running Chrome with no tab: make one, like Linux
    try {
      page = await (await fetch('http://127.0.0.1:9222/json/new?about:blank',
        { method: 'PUT', signal: AbortSignal.timeout(2000) })).json();
    } catch {}
  }
  if (!page?.webSocketDebuggerUrl) return 'error: Chrome did not open';
  const js = {
    browser_open: `location.href=${JSON.stringify(a.url)};'opening'`,
    browser_read: perf.browserReadJs(3000),
    browser_click: perf.browserClickJs(a.label || ''),
    browser_type: perf.browserTypeJs(a.field || '', a.text || ''),
  }[name];
  const run = (expr) => cdpRun(page.webSocketDebuggerUrl, expr);
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const beforeUrl = name === 'browser_open' || name === 'browser_click'
    ? await run('location.href') : '';
  const result = await run(js);
  if (String(result).startsWith('error: browser')) browser.cache.invalidate();
  if (name === 'browser_open') {
    if (String(result).startsWith('error:')) return result;
    // Wait for the URL to actually change (the old 200ms poll saw the
    // previous page 'complete' and returned it), then interactive + text.
    for (let i = 0; i < 80; i++) {
      if (perf.pageReady(await run(perf.pageStateJs), beforeUrl, i)) break;
      await sleep(50);
    }
    return run(perf.browserReadJs(3000));
  }
  if (name === 'browser_click') {
    if (String(result).startsWith('not found') || String(result).startsWith('ambiguous'))
      return result + '\n' + perf.retryHint('browser_click', 'error');
    if (String(result).includes('(navigating)')) {
      for (let i = 0; i < 80; i++) {
        if (perf.pageReady(await run(perf.pageStateJs), beforeUrl, i)) break;
        await sleep(50);
      }
      return result + '\n' + await run(perf.browserReadJs(800));
    }
    return String(result).includes('(no page change seen)')
      ? result + '\n' + perf.retryHint('browser_click', 'unchanged') : result;
  }
  if (name === 'browser_type' && /^(not found|no field|error:)/.test(String(result)))
    return result + '\n' + perf.retryHint('browser_type', 'error');
  return result;
}

// --- "Hey Skyglide" wake word, on-device via Windows speech (SAPI) ---
// Opt-in from the panel, like Mac. Runs only while disconnected, so it never
// fights the call for the mic or hears Skyglide's own voice.
const WAKE_SCRIPT = `
try {
  Add-Type -AssemblyName System.Speech
  $r = New-Object System.Speech.Recognition.SpeechRecognitionEngine
  $choices = New-Object System.Speech.Recognition.Choices
  $choices.Add(@('Hey Skyglide', 'Skyglide'))
  $gb = New-Object System.Speech.Recognition.GrammarBuilder
  $gb.Append($choices)
  $r.LoadGrammar((New-Object System.Speech.Recognition.Grammar($gb)))
  $r.SetInputToDefaultAudioDevice()
  Register-ObjectEvent -InputObject $r -EventName SpeechRecognized -Action {
    if ($Event.SourceEventArgs.Result.Confidence -ge 0.55) {
      [Console]::WriteLine('WAKE'); [Console]::Out.Flush()
    }
  } | Out-Null
  $r.RecognizeAsync([System.Speech.Recognition.RecognizeMode]::Multiple)
  [Console]::WriteLine('WAKE_READY'); [Console]::Out.Flush()
  while ($true) { Start-Sleep -Seconds 3600 }
} catch {
  [Console]::WriteLine('WAKE_ERR ' + $_.Exception.Message); [Console]::Out.Flush()
}
`;
let wakeProc = null, wakeWanted = false, connected = false, speedSide = 768;
function startWake() {
  if (wakeProc || connected || !wakeWanted) return;
  const encoded = Buffer.from(WAKE_SCRIPT, 'utf16le').toString('base64');
  // Identity-guarded handlers: a stopped listener's late exit used to
  // null the reference to its replacement, orphaning a live mic listener.
  const proc = spawn('powershell', ['-NoProfile', '-NoLogo', '-EncodedCommand', encoded], { windowsHide: true });
  wakeProc = proc;
  let buf = '';
  proc.stdout.on('data', (d) => {
    if (wakeProc !== proc || !wakeWanted || connected) return; // stale listener
    buf += d;
    const lines = buf.split(/\r?\n/); buf = lines.pop();
    for (const line of lines) {
      if (line.trim() === 'WAKE' && panel && !panel.isDestroyed()) {
        panel.show();
        panel.webContents.send('wake');
      } else if (line.startsWith('WAKE_ERR')) {
        wakeWanted = false;
        if (panel && !panel.isDestroyed()) panel.webContents.send('wake-unavailable');
      }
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
function stopWake() { const p = wakeProc; wakeProc = null; if (p) { try { p.kill(); } catch {} } }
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
  if (connected) stopWake(); else { startWake(); releaseHeld(); }
  if (overlay && !overlay.isDestroyed()) {
    if (connected) { fitOverlay(); overlay.showInactive(); }
    overlay.webContents.send('stop-show', connected);
    if (!connected) overlay.setIgnoreMouseEvents(true, { forward: true });
  }
});
ipcMain.on('overlay-clickable', (_, on) => {
  if (overlay && !overlay.isDestroyed())
    overlay.setIgnoreMouseEvents(!on, { forward: true });
});
ipcMain.on('release-held', () => releaseHeld());
ipcMain.on('stop', () => {
  if (panel && !panel.isDestroyed()) panel.webContents.send('stop');
});
ipcMain.on('quit', async () => { await releaseHeld(); app.quitting = true; app.quit(); });
ipcMain.on('type-box', () => toggleBar());

// --- Controls first, picture second, like Mac ---
// The foreground window's real buttons/fields via UI Automation: exact names
// and positions, far cheaper than a screenshot for the model to read. When
// the list is rich the screenshot is skipped; sparse, failed or look_again
// still gets the picture. Any UIA failure falls back to the picture.
const CONTROLS = `
$h = [In]::GetForegroundWindow()
if ($h -ne [IntPtr]::Zero) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $types = @('Button','Edit','MenuItem','ListItem','CheckBox','RadioButton','TabItem','Hyperlink','ComboBox')
  $script:found = @(); $script:seen = 0
  function Walk($el, $depth) {
    if ($script:found.Count -ge 48 -or $script:seen -ge 350 -or $depth -gt 7) { return }
    $script:seen++
    try {
      $c = $el.Current
      if ($c.Name -and $types -contains $c.ControlType.ProgrammaticName.Replace('ControlType.','')) {
        $r = $c.BoundingRectangle
        if ($r.Width -gt 0 -and $r.Width -lt 10000 -and $r.Height -gt 0 -and -not $c.IsOffscreen) {
          $script:found += ('{0}|{1}|{2}' -f ($c.Name -replace '[|\r\n]',' '), [Math]::Round($r.X + $r.Width/2), [Math]::Round($r.Y + $r.Height/2))
        }
      }
      $kids = $el.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
      foreach ($k in $kids) {
        Walk $k ($depth + 1)
        if ($script:found.Count -ge 48 -or $script:seen -ge 350) { break }
      }
    } catch {}
  }
  Walk $root 0
  $script:found -join "\`n"
}`;
let controlCache = new Map(), lastFingerprint = '';
let lastThumb = null;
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
  // Diff frames: unchanged skips the picture; partial change sends the crop.
  const grid = perf.gridFor(size.width, size.height);
  const small = thumb.resize({ width: grid.cols, height: grid.rows }).toBitmap();
  const thumbKey = display.id + ':' + size.width + 'x' + size.height;
  const diff = perf.diffBitmap(lastThumb?.key === thumbKey ? lastThumb.bmp : null,
    small, grid.cols, grid.rows);
  lastThumb = { key: thumbKey, bmp: small };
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
let omniFailedAt = 0;
async function omniElements(shotBase64) {
  // Optional local OmniParser server: names icons UIA cannot. Silent if absent.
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
async function observe(forceShot, actedName, needShot) {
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
        if (cs.width < 1024)
          crop = crop.resize({ width: 1024, height: Math.round(cs.height * 1024 / cs.width) });
        return { text: regionMod.regionNote(region), shot: crop.toJPEG(80).toString('base64') };
      }
    } catch {}
  }
  const d = activeDisplay().bounds;
  const controls = [];
  // Capture while UIA walks, like Linux/Mac, instead of paying both in
  // series when the control list turns out sparse.
  const picPromise = screenshot(!!(forceShot || needShot)).catch(() => null);
  {
    const out = await ps(CONTROLS);
    if (out && !out.startsWith('error:')) {
      for (const line of out.split('\n')) {
        const m = line.match(/^(.*)\|(-?\d+)\|(-?\d+)$/);
        if (!m) continue;
        // UIA centres are physical pixels; bounds are DIP. Convert first,
        // then exact-centre normalize (null = another monitor, dropped).
        let dip = { x: +m[2], y: +m[3] };
        try { dip = screen.screenToDipPoint(dip); } catch {}
        const x = perf.normCentre(dip.x, d.x, d.width);
        const y = perf.normCentre(dip.y, d.y, d.height);
        if (x != null && y != null) controls.push({ label: m[1].trim(), x, y });
      }
    }
  }
  const cleaned = perf.cleanControls(controls, 48);
  controls.length = 0; controls.push(...cleaned);
  // click_named cache replaced per observe; duplicates kept so matchControl
  // can say "ambiguous" instead of silently dropping or guessing.
  controlCache = new Map(controls.map((c, i) =>
    [perf.norm(c.label) + '#' + i, { ...c, at: Date.now() }]));
  const fingerprint = perf.fingerprint(controls);
  const changed = fingerprint !== lastFingerprint;
  if (controls.length) lastFingerprint = fingerprint;
  const clickish = perf.missedClick(actedName);
  if (!needShot && controls.length >= 6 && !(clickish && !changed)) {
    return { shot: null, text: 'Controls on screen (exact — click_named by label, look_again for the picture):\n' +
      controls.map((c) => '- ' + c.label + ' (' + c.x + ',' + c.y + ')').join('\n') };
  }
  const pic = await picPromise;
  let text = clickish && controls.length >= 6 && !changed
    ? perf.retryHint(actedName, 'unchanged') : '';
  if (pic?.unchanged && !forceShot) {
    const list = controls.length ? '\nControls on screen (click_named by label):\n' +
      controls.map((c) => '- ' + c.label + ' (' + c.x + ',' + c.y + ')').join('\n') : '';
    if (!clickish)
      return { shot: null, text: 'Screen unchanged since the last picture.' + list };
    // A click that changed nothing forces the picture, like Mac/Linux:
    // a hint alone left the model retrying blind against the same screen.
    return { shot: pic.thumb ? pic.thumb.toJPEG(55).toString('base64') : null,
      text: (text || perf.retryHint(actedName, 'unchanged')) + list };
  }
  if (controls.length < 4 || (clickish && !changed)) { // Omni only sparse/missed
    const icons = perf.mergeIcons(controls,
      perf.remapIcons(await omniElements(pic?.shot), pic?.crop))
      .slice(controls.length);
    if (icons.length) {
      icons.forEach((c, i) => controlCache.set(
        perf.norm(c.label) + '#icon' + i, { ...c, at: Date.now() }));
      text += (text ? '\n' : '') + 'Icons on screen (click_named by label):\n' +
        icons.map((c) => '- ' + c.label + ' (' + c.x + ',' + c.y + ')').join('\n');
    }
  }
  if (pic?.note) text += (text ? '\n' : '') + pic.note;
  return { text, shot: pic?.shot || null };
}
ipcMain.handle('observe', async (_, opts) => {
  try { return await observe(!!opts?.force, opts?.acted || '', !!opts?.shot); }
  catch { const p = await screenshot(true).catch(() => null); return { text: p?.note || '', shot: p?.shot || null }; }
});

// One tool, no screenshot: the panel observes once after the whole batch,
// like Mac, instead of paying 700 ms + a picture for every single step.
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
ipcMain.handle('update-install', async () => {
  const releases = 'https://github.com/krishbuilds01/skyglide/releases/latest';
  const fallback = (reason) => { shell.openExternal(releases); return { ok: false, opened: true, reason }; };
  // electron-builder portable sets this to the EXE the user launched;
  // process.execPath is the extracted copy in temp, never swap that.
  const target = process.env.PORTABLE_EXECUTABLE_FILE;
  if (!target) return fallback('not running the portable EXE, download the new one');
  try {
    const r = await fetch('https://api.github.com/repos/krishbuilds01/skyglide/releases/latest',
      { headers: { 'User-Agent': 'Skyglide' }, signal: AbortSignal.timeout(15000) });
    if (!r.ok) return fallback('release check failed (' + r.status + ')');
    const rel = await r.json();
    if (!isNewer(rel.tag_name, app.getVersion())) return { ok: false, reason: 'already on the latest version' };
    const asset = pickWindowsAsset(rel.assets, process.arch);
    if (!asset) return fallback('no Windows EXE in ' + rel.tag_name + ' yet');
    const dl = await fetch(asset.browser_download_url, { signal: AbortSignal.timeout(600000) });
    if (!dl.ok || !dl.body) return fallback('download failed (' + dl.status + ')');
    const downloaded = path.join(os.tmpdir(), 'Skyglide-update-' + rel.tag_name + '.exe');
    const { pipeline } = require('stream/promises');
    const { Readable } = require('stream');
    await pipeline(Readable.fromWeb(dl.body), fs.createWriteStream(downloaded));
    if (asset.size && fs.statSync(downloaded).size !== asset.size)
      return fallback('download was incomplete, try again');
    const helper = path.join(os.tmpdir(), 'skyglide-update.ps1');
    fs.writeFileSync(helper, updateScript({ pid: process.pid, downloaded, target }));
    spawn('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', helper],
      { detached: true, windowsHide: true }).unref();
    app.quitting = true;
    setTimeout(() => app.quit(), 400);
    return { ok: true };
  } catch (e) { return fallback('update failed: ' + e.message); }
});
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

if (!app.requestSingleInstanceLock()) app.quit();
app.on('second-instance', () => { if (panel && !panel.isDestroyed()) { panel.show(); panel.focus(); } });
process.on('uncaughtException', (e) => {
  try { const log = path.join(app.getPath('userData'), 'launch.log');
    try { if (fs.statSync(log).size > 262144) fs.renameSync(log, log + '.old'); } catch {}
    fs.appendFileSync(log, new Date().toISOString() + ' ' + e.stack + '\n'); } catch {}
  try { dialog.showErrorBox('Skyglide hit a problem', String(e.message || e)); } catch {}
});
app.whenReady().then(() => {
  const d = screen.getPrimaryDisplay().workArea;
  const panelH = Math.min(740, d.height);
  panel = new BrowserWindow({ width: 360, height: panelH, frame: false, transparent: true, resizable: false, show: false,
    webPreferences: { nodeIntegration: true, contextIsolation: false } });
  panel.loadFile(path.join(__dirname, 'panel.html'));
  panel.on('close', (e) => { if (!app.quitting) { e.preventDefault(); panel.hide(); } });
  panel.setPosition(Math.max(d.x, d.x + d.width - 380), Math.max(d.y, d.y + d.height - panelH - 20));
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
  ps('1').catch(() => {});
  // Scheduled routines: 30 s check, fire via the panel command path
  // (confirm gate still applies inside the task).
  setInterval(() => {
    if (!schedules) return;
    for (const e of schedules.due(new Date())) {
      let steps = '';
      try {
        steps = JSON.parse(fs.readFileSync(
          path.join(app.getPath('home'), '.skyglide-memory.json'), 'utf8'))[e.name] || '';
      } catch {}
      // Routine deleted after scheduling: an empty instruction made
      // the model improvise a task nobody asked for.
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
  stopWake();
  if (!quitReleased && (heldKeys.size || heldMouse)) {
    e.preventDefault();
    releaseHeld().finally(() => { quitReleased = true; ps.close(); app.quit(); });
  } else ps.close();
});
