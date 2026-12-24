// OS driver for the MCP server: real mouse/keyboard/screen, no Electron.
// Coordinates are 0-999 across the main display, same as the Skyglide app,
// so a model can reuse what it sees in a screenshot. Every helper runs via
// execFile argv (never a shell string), so typed text cannot inject commands.
const { execFile } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

function run(cmd, args, input) {
  return new Promise((resolve) => {
    const child = execFile(cmd, args, { timeout: 15000, maxBuffer: 32 * 1024 * 1024 },
      (err, stdout) => resolve(err ? null : stdout));
    child.stdin.on('error', () => {});
    child.stdin.end(input || '');
  });
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
// Unique temp file per shot: a predictable name in /tmp can be pre-linked
// by another local process and the screenshot tool would write through it.
const shotFile = (ext) => path.join(
  fs.mkdtempSync(path.join(os.tmpdir(), 'skyglide-mcp-')), 'shot' + ext);
const clamp999 = (v) => Math.min(999, Math.max(0, Math.round(Number(v) || 0)));

// 1x1 transparent PNG, only for the fake test driver.
const FAKE_PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=';

// "ctrl+shift+t" -> xdotool key syntax, null if unknown (mirrors
// linux/tools.js; duplicated so mcp/ works copied on its own).
const KEY = { enter: 'Return', return: 'Return', tab: 'Tab', escape: 'Escape',
  esc: 'Escape', backspace: 'BackSpace', delete: 'Delete', space: 'space',
  up: 'Up', down: 'Down', left: 'Left', right: 'Right', home: 'Home',
  end: 'End', pageup: 'Prior', pagedown: 'Next', insert: 'Insert', ctrl: 'ctrl',
  control: 'ctrl', alt: 'alt', shift: 'shift', win: 'super', cmd: 'super',
  super: 'super', meta: 'super', command: 'super', option: 'alt', opt: 'alt',
  page_down: 'Next', page_up: 'Prior', pgdn: 'Next', pgup: 'Prior',
  del: 'Delete', ins: 'Insert', spacebar: 'space', space_bar: 'space',
  forward_delete: 'Delete', forwarddelete: 'Delete', back_space: 'BackSpace',
  caps_lock: 'Caps_Lock', capslock: 'Caps_Lock',
  printscreen: 'Print', print_screen: 'Print', numlock: 'Num_Lock',
  num_lock: 'Num_Lock', scrolllock: 'Scroll_Lock', pause: 'Pause', menu: 'Menu',
  volume_up: 'XF86AudioRaiseVolume', volumeup: 'XF86AudioRaiseVolume',
  vol_up: 'XF86AudioRaiseVolume', volume_down: 'XF86AudioLowerVolume',
  volumedown: 'XF86AudioLowerVolume', vol_down: 'XF86AudioLowerVolume',
  mute: 'XF86AudioMute', play_pause: 'XF86AudioPlay', playpause: 'XF86AudioPlay',
  play: 'XF86AudioPlay', next_track: 'XF86AudioNext', nexttrack: 'XF86AudioNext',
  previous_track: 'XF86AudioPrev', prev_track: 'XF86AudioPrev',
  previoustrack: 'XF86AudioPrev', brightness_up: 'XF86MonBrightnessUp',
  brightnessup: 'XF86MonBrightnessUp', brightness_down: 'XF86MonBrightnessDown',
  brightnessdown: 'XF86MonBrightnessDown', break: 'Pause',
  numpad_decimal: 'KP_Decimal', numpad_enter: 'KP_Enter',
  numpad_plus: 'KP_Add', numpad_minus: 'KP_Subtract',
  numpad_multiply: 'KP_Multiply', numpad_divide: 'KP_Divide',
  kp_add: 'KP_Add', kp_plus: 'KP_Add', numpad_add: 'KP_Add',
  kp_subtract: 'KP_Subtract', kp_minus: 'KP_Subtract',
  numpad_subtract: 'KP_Subtract', kp_multiply: 'KP_Multiply',
  kp_divide: 'KP_Divide', kp_decimal: 'KP_Decimal',
  kp_enter: 'KP_Enter', kp_equal: 'KP_Equal', numpad_equal: 'KP_Equal',
  volume_mute: 'XF86AudioMute', media_play: 'XF86AudioPlay',
  media_stop: 'XF86AudioStop', media_next: 'XF86AudioNext',
  media_previous: 'XF86AudioPrev', media_prev: 'XF86AudioPrev',
  media_pause: 'XF86AudioPause', stop_media: 'XF86AudioStop',
  browser_back: 'XF86Back', browser_forward: 'XF86Forward',
  browser_refresh: 'XF86Reload', browser_search: 'XF86Search',
  browser_home: 'XF86HomePage', browser_stop: 'XF86Stop',
  mic_mute: 'XF86AudioMicMute', backtick: 'grave',
  arrow_up: 'Up', arrow_down: 'Down',
  arrow_left: 'Left', arrow_right: 'Right', minus: 'minus', equal: 'equal', equals: 'equal', plus: 'plus',
  comma: 'comma', period: 'period', slash: 'slash', semicolon: 'semicolon',
  apostrophe: 'apostrophe', grave: 'grave', backslash: 'backslash',
  bracketleft: 'bracketleft', bracketright: 'bracketright',
  '-': 'minus', '=': 'equal', ',': 'comma', '.': 'period', '/': 'slash',
  ';': 'semicolon', "'": 'apostrophe', '`': 'grave', '\\': 'backslash',
  '[': 'bracketleft', ']': 'bracketright' };
for (let i = 1; i <= 24; i++) KEY['f' + i] = 'F' + i;
for (let i = 0; i <= 9; i++)
  KEY['numpad' + i] = KEY['numpad_' + i] = KEY['kp_' + i] = KEY['kp' + i] = 'KP_' + i;
KEY.media_play_pause = 'XF86AudioPlay';
KEY.left_alt = 'Alt_L'; KEY.right_alt = 'Alt_R';
KEY.left_ctrl = 'Control_L'; KEY.right_ctrl = 'Control_R';
KEY.left_shift = 'Shift_L'; KEY.right_shift = 'Shift_R';
KEY.left_super = 'Super_L'; KEY.right_super = 'Super_R';
KEY.altgr = 'Alt_R'; KEY.left_option = 'Alt_L'; KEY.right_option = 'Alt_R';
KEY.left_command = 'Super_L'; KEY.right_command = 'Super_R';
KEY.left_win = 'Super_L'; KEY.right_win = 'Super_R';
KEY.left_meta = 'Super_L'; KEY.right_meta = 'Super_R';
KEY.left_control = 'Control_L'; KEY.right_control = 'Control_R';
KEY.context_menu = 'Menu'; KEY.apps = 'Menu';
KEY.calculator = 'XF86Calculator'; KEY.mail = 'XF86Mail';
KEY.browser = 'XF86WWW'; KEY.search_key = 'XF86Search';
KEY.favorites = 'XF86Favorites'; KEY.sleep = 'XF86Sleep';
KEY.numpad_period = 'KP_Decimal'; KEY.kp_period = 'KP_Decimal';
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
  KEY[a] = KEY[b];
KEY.compose = 'Multi_key'; KEY.multi_key = 'Multi_key';
KEY.zoom_in = 'XF86ZoomIn';
KEY.zoom_out = 'XF86ZoomOut';
KEY.zoom_reset = 'XF86ZoomReset';
KEY.search = 'XF86Search';
KEY.wake = 'XF86WakeUp';
KEY.wake_up = 'XF86WakeUp';
KEY.power = 'XF86PowerOff';
KEY.eject = 'XF86Eject';
KEY.open = 'XF86Open';
KEY.close = 'XF86Close';
KEY.new = 'XF86New';
KEY.save = 'XF86Save';
KEY.undo = 'XF86Undo';
KEY.redo = 'XF86Redo';
KEY.cut = 'XF86Cut';
KEY.copy = 'XF86Copy';
KEY.paste = 'XF86Paste';
KEY.wifi = 'XF86WLAN';
KEY.bluetooth = 'XF86Bluetooth';
KEY.airplane_mode = 'XF86RFKill';
KEY.lock = 'XF86ScreenSaver';
KEY.help = 'Help';
KEY.find = 'Find';
KEY.print = 'Print';
KEY.fullscreen = 'XF86FullScreen';
KEY.screenshot = 'Print';
KEY.camera = 'XF86WebCam';
KEY.display = 'XF86Display';
KEY.touchpad = 'XF86TouchpadToggle';
KEY.kbd_brightness_up = 'XF86KbdBrightnessUp';
KEY.kbd_brightness_down = 'XF86KbdBrightnessDown';
KEY.rotate = 'XF86RotateWindows';
KEY.task_view = 'XF86TaskPane';
KEY.show_desktop = 'XF86TaskPane';
KEY.documents = 'XF86Documents';
KEY.music = 'XF86Music';
KEY.pictures = 'XF86Pictures';
KEY.video = 'XF86Video';
KEY.shop = 'XF86Shop';
KEY.messenger = 'XF86Messenger';
KEY.news = 'XF86News';
KEY.suspend = 'XF86Suspend';
KEY.logout = 'XF86LogOff';
KEY.terminal = 'XF86Terminal';
KEY.tools = 'XF86Tools';
KEY.battery = 'XF86Battery';
KEY.record = 'XF86AudioRecord';
KEY.rewind = 'XF86AudioRewind';
KEY.fast_forward = 'XF86AudioForward';
KEY.channel_up = 'XF86ChannelUp';
KEY.channel_down = 'XF86ChannelDown';
KEY.computer = 'XF86MyComputer';
KEY.bookmarks = 'XF86Favorites';
KEY.home_page = 'XF86HomePage';
KEY.back = 'XF86Back';
KEY.forward = 'XF86Forward';
KEY.refresh = 'XF86Reload';
KEY.stop = 'XF86Stop';
KEY.exit = 'XF86Exit';
KEY.edit = 'XF86Edit';
KEY.cancel = 'XF86Cancel';
KEY.media = 'XF86AudioMedia';
KEY.file = 'XF86Explorer';
KEY.calendar = 'XF86Calendar';
KEY.emoji = 'XF86EmojiPicker';
KEY.dictate = 'XF86Dictate';
KEY.do_not_disturb = 'XF86DoNotDisturb';
const SHIFTED = { '!': '1', '@': '2', '#': '3', '$': '4', '%': '5', '^': '6',
  '&': '7', '*': '8', '(': '9', ')': '0', '_': '-', '{': '[', '}': ']',
  '|': '\\', ':': ';', '"': "'", '<': ',', '>': '.', '?': '/', '~': '`' };
// Symbol names people say ("ctrl+underscore", "ctrl+tilde"): the shifted
// character itself was accepted, its name was an unknown key everywhere.
const SYMBOL_NAMES = { underscore: '_', tilde: '~', pipe: '|', colon: ':',
  quote: '"', double_quote: '"', doublequote: '"', single_quote: "'",
  less: '<', greater: '>', question: '?', exclaim: '!', exclamation: '!',
  at: '@', hash: '#', pound: '#', dollar: '$', percent: '%', caret: '^',
  ampersand: '&', asterisk: '*', star: '*', left_paren: '(', open_paren: '(',
  right_paren: ')', close_paren: ')', left_brace: '{', right_brace: '}',
  left_bracket: '[', right_bracket: ']', dot: '.', full_stop: '.',
  hyphen: '-', dash: '-' };
function keyCombo(keys) {
  const text = String(keys || '').trim().toLowerCase();
  // "page down" / "arrow left" like linux/tools.js; lone '-' is minus.
  const names = text.split('+').map((k) => { k = k.trim();
    const n = k.length > 1 ? k.replace(/[\s-]+/g, '_') : k;
    return SYMBOL_NAMES[n] || n; });
  if (text === '+' || text.endsWith('++')) names.splice(names.length - 2, 2, 'plus');
  if (!names.length || names.some((k) => !k)) return null;
  // Shifted symbols are shift+base: xdotool 'ctrl+!' presses ctrl alone.
  const expanded = names.flatMap((k) => SHIFTED[k]
    ? (names.includes('shift') ? [SHIFTED[k]] : ['shift', SHIFTED[k]]) : [k]);
  const mapped = expanded.map((k) => KEY[k] || (k.length === 1 ? k : null));
  if (mapped.includes(null)) return null;
  // "a+b" / "ctrl+ctrl+c" are typos, not combos (other platforms reject too).
  const mods = ['ctrl', 'alt', 'shift', 'super',
    'Alt_L', 'Alt_R', 'Control_L', 'Control_R', 'Shift_L', 'Shift_R',
    'Super_L', 'Super_R'];
  if (mapped.filter((k) => !mods.includes(k)).length > 1) return null;
  if (new Set(mapped).size !== mapped.length) return null;
  return mapped.join('+');
}

function fakeDriver() {
  const log = process.env.SKYGLIDE_MCP_FAKE_LOG;
  const note = (entry) => { if (log) fs.appendFileSync(log, JSON.stringify(entry) + '\n'); };
  return {
    async screenshot() { note({ tool: 'screenshot' }); return { data: FAKE_PNG, mimeType: 'image/png' }; },
    async click(x, y, button, clicks) { note({ tool: 'click', x, y, button, clicks }); return `clicked ${x},${y}`; },
    async type(text, pressEnter) { note({ tool: 'type', text, pressEnter }); return 'typed'; },
    async scroll(x, y, direction, amount) { note({ tool: 'scroll', x, y, direction, amount }); return 'scrolled'; },
    async hotkey(keys) { note({ tool: 'hotkey', keys }); return 'pressed ' + keys; },
    async observe() {
      note({ tool: 'observe' });
      return { text: 'Active window: Fake (test driver)\nCursor: 500,500', data: FAKE_PNG, mimeType: 'image/png' };
    },
  };
}

// Cached 60 s: display size rarely changes, and a process spawn per click
// was half the click latency (162 ms measured, two xdotool spawns).
let sizeCache = null, sizeAt = 0;
async function linuxSize() {
  if (sizeCache && Date.now() - sizeAt < 60000) return sizeCache;
  const out = await run('xdotool', ['getdisplaygeometry']);
  const m = String(out || '').match(/(\d+)\s+(\d+)/);
  sizeCache = m ? { w: +m[1], h: +m[2] } : { w: 1920, h: 1080 };
  sizeAt = Date.now();
  return sizeCache;
}

function linuxDriver() {
  const px = async (x, y) => {
    const { w, h } = await linuxSize();
    return [Math.round(clamp999(x) / 999 * (w - 1)), Math.round(clamp999(y) / 999 * (h - 1))];
  };
  let shotTool = null; // winner cached: probing 4 missing tools per shot was pure spawn latency
  async function screenshot() {
    const { w, h } = await linuxSize();
    // First tool that exists wins; ffmpeg x11grab is the common fallback.
    // ffmpeg writes JPEG: measured 162 ms vs 281 ms for PNG in Xvfb.
    const all = [
      ['grim', ['FILE.png'], 'image/png'],
      ['scrot', ['-o', 'FILE.png'], 'image/png'],
      ['gnome-screenshot', ['-f', 'FILE.png'], 'image/png'],
      ['import', ['-window', 'root', 'FILE.png'], 'image/png'],
      ['ffmpeg', ['-y', '-loglevel', 'error', '-f', 'x11grab',
        '-video_size', w + 'x' + h, '-i', process.env.DISPLAY || ':0',
        '-frames:v', '1', '-q:v', '6', 'FILE.jpg'], 'image/jpeg'],
    ];
    const tries = shotTool ? all.filter(([cmd]) => cmd === shotTool) : all;
    for (const [cmd, args, mimeType] of tries) {
      const file = shotFile(mimeType === 'image/jpeg' ? '.jpg' : '.png');
      const realArgs = args.map((x) => x.replace('FILE.png', file).replace('FILE.jpg', file));
      if (await run(cmd, realArgs) !== null && fs.existsSync(file) && fs.statSync(file).size > 0) {
        shotTool = cmd;
        const data = fs.readFileSync(file).toString('base64');
        fs.rmSync(path.dirname(file), { recursive: true, force: true });
        return { data, mimeType };
      }
      fs.rmSync(path.dirname(file), { recursive: true, force: true });
    }
    shotTool = null; // cached tool broke: re-probe next time
    throw new Error('no screenshot tool found — install grim (Wayland) or scrot (X11)');
  }
  return {
    screenshot,
    async click(x, y, button, clicks) {
      const [pxX, pxY] = await px(x, y);
      const btn = { left: 1, middle: 2, right: 3 }[button] || 1;
      const args = ['mousemove', String(pxX), String(pxY)];
      for (let i = 0; i < clicks; i++) args.push('click', String(btn));
      if (await run('xdotool', args) === null)
        throw new Error('xdotool failed — install xdotool (X11/XWayland only)');
      return `clicked ${clamp999(x)},${clamp999(y)}`;
    },
    async type(text, pressEnter) {
      if (await run('xdotool', ['type', '--clearmodifiers', '--delay', '0', '--', text]) === null)
        throw new Error('xdotool failed — install xdotool (X11/XWayland only)');
      if (pressEnter && await run('xdotool', ['key', 'Return']) === null)
        throw new Error('typed, but Enter failed (xdotool)');
      return 'typed';
    },
    async scroll(x, y, direction, amount) {
      const [pxX, pxY] = await px(x, y);
      const btn = { up: 4, down: 5, left: 6, right: 7 }[direction] || 5;
      const notches = Math.max(1, Math.min(50, Math.round((amount || 500) / 40)));
      const args = ['mousemove', String(pxX), String(pxY), 'click',
        '--repeat', String(notches), '--delay', '10', String(btn)];
      if (await run('xdotool', args) === null)
        throw new Error('xdotool failed — install xdotool (X11/XWayland only)');
      return 'scrolled ' + direction;
    },
    async hotkey(keys) {
      const combo = keyCombo(keys);
      const raw = String(keys || '').trim().toLowerCase();
      const names = raw.split('+').map((k) => { k = k.trim();
        const n = k.length > 1 ? k.replace(/[\s-]+/g, '_') : k;
        return SYMBOL_NAMES[n] || n; }).filter(Boolean);
      if (raw === '+' || raw.endsWith('++')) names.push('plus');
      if (!combo || names.every((k) => ['ctrl','control','alt','shift','win',
          'cmd','super','meta','command','option','opt'].includes(k)))
        throw new Error('unknown key in "' + keys + '"');
      if (await run('xdotool', ['key', combo]) === null)
        throw new Error('xdotool failed — install xdotool (X11/XWayland only)');
      return 'pressed ' + keys;
    },
    async observe() {
      const [title, mouse, shot] = await Promise.all([
        run('xdotool', ['getactivewindow', 'getwindowname']),
        run('xdotool', ['getmouselocation']),
        screenshot().catch((e) => ({ error: e.message })),
      ]);
      const text = 'Active window: ' + (String(title || '').trim() || 'unknown') +
        '\nCursor: ' + (String(mouse || '').trim() || 'unknown') +
        (shot.error ? '\nScreenshot unavailable: ' + shot.error : '');
      return { text, data: shot.data, mimeType: shot.mimeType };
    },
  };
}

function macDriver() {
  // screencapture is built in; clicks/typing go through System Events, which
  // needs the terminal/app running this server in Accessibility settings.
  const osa = async (script) => {
    if (await run('osascript', ['-e', script]) === null)
      throw new Error('osascript failed — allow Accessibility for the app running this server');
  };
  let sizeCache = null, sizeAt = 0;
  async function size() {
    if (sizeCache && Date.now() - sizeAt < 60000) return sizeCache;
    const out = await run('osascript', ['-e',
      'tell application "Finder" to get bounds of window of desktop']);
    const m = String(out || '').match(/\d+,\s*\d+,\s*(\d+),\s*(\d+)/);
    sizeCache = m ? { w: +m[1], h: +m[2] } : { w: 1440, h: 900 };
    sizeAt = Date.now();
    return sizeCache;
  }
  async function screenshot() {
    const file = shotFile('.png');
    if (await run('screencapture', ['-x', file]) === null) {
      fs.rmSync(path.dirname(file), { recursive: true, force: true });
      throw new Error('screencapture failed — allow Screen Recording for the app running this server');
    }
    const data = fs.readFileSync(file).toString('base64');
    fs.rmSync(path.dirname(file), { recursive: true, force: true });
    return { data, mimeType: 'image/png' };
  }
  return {
    screenshot,
    async click(x, y, button, clicks) {
      const { w, h } = await size();
      const pxX = Math.round(clamp999(x) / 999 * (w - 1));
      const pxY = Math.round(clamp999(y) / 999 * (h - 1));
      if (button === 'middle')
        throw new Error('middle click not supported via MCP on Mac');
      const kind = button === 'right' ? 'right click' : 'click';
      for (let i = 0; i < clicks; i++) {
        await osa(`tell application "System Events" to ${kind} at {${pxX}, ${pxY}}`);
        if (i < clicks - 1) await sleep(120);
      }
      return `clicked ${clamp999(x)},${clamp999(y)}`;
    },
    async type(text, pressEnter) {
      // Text travels via argv to a helper env var, never inside the script.
      const child = await new Promise((resolve) => {
        execFile('osascript', ['-e',
          'tell application "System Events" to keystroke (system attribute "SKYGLIDE_TYPE")'],
          { timeout: 15000, env: { ...process.env, SKYGLIDE_TYPE: text } },
          (err) => resolve(err ? null : 'ok'));
      });
      if (child === null) throw new Error('osascript failed — allow Accessibility for the app running this server');
      if (pressEnter) await osa('tell application "System Events" to key code 36');
      return 'typed';
    },
    async scroll(x, y, direction, amount) {
      // No scroll-wheel event in System Events; page keys are the honest
      // approximation (amount ~500 = half a screen = one page).
      const code = { down: 121, up: 116, right: 124, left: 123 }[direction] || 121;
      const pages = Math.max(1, Math.min(10, Math.round((amount || 500) / 500)));
      for (let i = 0; i < pages; i++)
        await osa('tell application "System Events" to key code ' + code);
      return 'scrolled ' + direction;
    },
    async hotkey(keys) {
      const raw = String(keys || '').trim().toLowerCase();
      const names = raw.split('+').map((k) => { k = k.trim();
        const n = k.length > 1 ? k.replace(/[\s-]+/g, '_') : k;
        return SYMBOL_NAMES[n] || n; }).filter(Boolean);
      if (raw === '+' || raw.endsWith('++')) names.push('plus');
      const mods = { cmd: 'command down', command: 'command down',
        meta: 'command down', super: 'command down', win: 'command down',
        ctrl: 'control down', control: 'control down',
        alt: 'option down', option: 'option down', opt: 'option down',
        shift: 'shift down', left_alt: 'option down',
        right_alt: 'option down', left_ctrl: 'control down',
        right_ctrl: 'control down', left_shift: 'shift down',
        right_shift: 'shift down', left_super: 'command down',
        right_super: 'command down', altgr: 'option down',
        left_option: 'option down', right_option: 'option down',
        left_command: 'command down', right_command: 'command down',
        left_win: 'command down', right_win: 'command down',
        left_meta: 'command down', right_meta: 'command down',
        left_control: 'control down', right_control: 'control down',
        lshift: 'shift down', rshift: 'shift down', lctrl: 'control down',
        rctrl: 'control down', lalt: 'option down', ralt: 'option down',
        lsuper: 'command down', rsuper: 'command down', alt_gr: 'option down',
        shift_left: 'shift down', shift_right: 'shift down',
        ctrl_left: 'control down', ctrl_right: 'control down',
        alt_left: 'option down', alt_right: 'option down' };
      const codes = { enter: 36, return: 36, tab: 48, escape: 53, esc: 53,
        backspace: 51, delete: 117, space: 49, up: 126, down: 125,
        left: 123, right: 124, home: 115, end: 119, pageup: 116, pagedown: 121,
        page_up: 116, page_down: 121, arrow_up: 126, arrow_down: 125,
        arrow_left: 123, arrow_right: 124, minus: 27, equal: 24, equals: 24,
        comma: 43, period: 47, slash: 44, semicolon: 41, apostrophe: 39,
        grave: 50, backslash: 42, bracketleft: 33, bracketright: 30, plus: 24,
        del: 117, forwarddelete: 117, forward_delete: 117, pgdn: 121, pgup: 116,
        spacebar: 49, space_bar: 49, capslock: 57, caps_lock: 57,
        printscreen: 105, print_screen: 105, prtsc: 105, caps: 57,
        numlock: 71, num_lock: 71,
        insert: 114, ins: 114, numpad_decimal: 65, numpad_enter: 76,
        numpad_plus: 69, numpad_minus: 78, numpad_multiply: 67,
        numpad_divide: 75, kp_add: 69, kp_plus: 69, numpad_add: 69,
        kp_subtract: 78, kp_minus: 78, numpad_subtract: 78,
        kp_multiply: 67, kp_divide: 75, kp_decimal: 65, kp_enter: 76,
        kp_equal: 81, numpad_equal: 81, numpad_period: 65, kp_period: 65,
        '-': 27, '=': 24, ',': 43, '.': 47, '/': 44, ';': 41, "'": 39,
        '`': 50, '\\': 42, '[': 33, ']': 30 };
      for (let i = 1; i <= 20; i++) codes['f' + i] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90][i - 1];
      [82, 83, 84, 85, 86, 87, 88, 89, 91, 92].forEach((c, i) => {
        codes['numpad' + i] = codes['numpad_' + i] =
          codes['kp_' + i] = codes['kp' + i] = c; });
      // plus is shift+equal (code 24 alone types '='); duplicate
      // modifiers (ctrl+control) made System Events refuse the combo.
      if (names.includes('plus') && !names.includes('shift')) names.push('shift');
      // "cmd+!" is cmd+shift+1, not an unknown key (app parity).
      const shiftedAt = names.findIndex((n) => SHIFTED[n]);
      if (shiftedAt >= 0) { names[shiftedAt] = SHIFTED[names[shiftedAt]];
        if (!names.includes('shift')) names.push('shift'); }
      const using = [...new Set(names.filter((n) => mods[n]).map((n) => mods[n]))];
      const plain = names.filter((n) => !mods[n]);
      if (plain.length !== 1) throw new Error('unknown key in "' + keys + '"');
      const key = plain[0];
      const suffix = using.length ? ' using {' + using.join(', ') + '}' : '';
      if (codes[key] != null)
        await osa('tell application "System Events" to key code ' + codes[key] + suffix);
      else if (/^[a-z0-9]$/.test(key))
        await osa('tell application "System Events" to keystroke "' + key + '"' + suffix);
      else throw new Error('unknown key in "' + keys + '"');
      return 'pressed ' + keys;
    },
    async observe() {
      const [title, shot] = await Promise.all([
        run('osascript', ['-e',
          'tell application "System Events" to get name of first process whose frontmost is true']),
        screenshot().catch((e) => ({ error: e.message })),
      ]);
      const text = 'Active app: ' + (String(title || '').trim() || 'unknown') +
        (shot.error ? '\nScreenshot unavailable: ' + shot.error : '');
      return { text, data: shot.data, mimeType: shot.mimeType };
    },
  };
}

function windowsDriver() {
  // PowerShell + user32, same approach as windows/ps.js. Text is passed via
  // stdin, coordinates are validated numbers, so nothing is interpolated raw.
  const ps = (script, input) => run('powershell.exe',
    ['-NoProfile', '-NonInteractive', '-Command', script], input);
  const mouse = `
    Add-Type @"
    using System; using System.Runtime.InteropServices;
    public class M { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
      [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
      [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i); }
"@`;
  async function screenshot() {
    const file = shotFile('.png');
    const script = `Add-Type -AssemblyName System.Windows.Forms,System.Drawing;
      $b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;
      $bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height;
      $g=[System.Drawing.Graphics]::FromImage($bmp);
      $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);
      $bmp.Save('${file.replace(/'/g, "''")}'); $g.Dispose(); $bmp.Dispose()`;
    if (await ps(script) === null || !fs.existsSync(file)) {
      fs.rmSync(path.dirname(file), { recursive: true, force: true });
      throw new Error('screenshot failed via PowerShell');
    }
    const data = fs.readFileSync(file).toString('base64');
    fs.rmSync(path.dirname(file), { recursive: true, force: true });
    return { data, mimeType: 'image/png' };
  }
  return {
    screenshot,
    async click(x, y, button, clicks) {
      const down = { left: 0x0002, right: 0x0008, middle: 0x0020 }[button] || 0x0002;
      const up = down * 2;
      const script = mouse + `
        $w=[M]::GetSystemMetrics(0); $h=[M]::GetSystemMetrics(1);
        [M]::SetCursorPos([int](${clamp999(x)}/999*($w-1)),[int](${clamp999(y)}/999*($h-1)));
        for($i=0;$i -lt ${clicks};$i++){ [M]::mouse_event(${down},0,0,0,[IntPtr]::Zero);
          Start-Sleep -Milliseconds 40; [M]::mouse_event(${up},0,0,0,[IntPtr]::Zero);
          if($i -lt ${clicks - 1}){ Start-Sleep -Milliseconds 80 } }`;
      if (await ps(script) === null) throw new Error('click failed via PowerShell');
      return `clicked ${clamp999(x)},${clamp999(y)}`;
    },
    async type(text, pressEnter) {
      const script = `Add-Type -AssemblyName System.Windows.Forms;
        $t=[Console]::In.ReadToEnd();
        [System.Windows.Forms.SendKeys]::SendWait(($t -replace '([+^%~(){}\\[\\]])','{$1}'))` +
        (pressEnter ? '; [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")' : '');
      if (await ps(script, text) === null) throw new Error('type failed via PowerShell');
      return 'typed';
    },
    async scroll(x, y, direction, amount) {
      const horiz = direction === 'left' || direction === 'right';
      const sign = direction === 'up' || direction === 'right' ? 1 : -1;
      const delta = sign * Math.round(Math.min(5000, Math.max(20, amount || 500)));
      const script = mouse + `
        $w=[M]::GetSystemMetrics(0); $h=[M]::GetSystemMetrics(1);
        [M]::SetCursorPos([int](${clamp999(x)}/999*($w-1)),[int](${clamp999(y)}/999*($h-1)));
        [M]::mouse_event(${horiz ? 4096 : 2048},0,0,${delta},[IntPtr]::Zero)`;
      if (await ps(script) === null) throw new Error('scroll failed via PowerShell');
      return 'scrolled ' + direction;
    },
    async hotkey(keys) {
      // SendKeys syntax: ^ ctrl, % alt, + shift, {ENTER} etc. Key names
      // are validated against a fixed map, never interpolated raw.
      const raw = String(keys || '').trim().toLowerCase();
      const names = raw.split('+').map((k) => { k = k.trim();
        const n = k.length > 1 ? k.replace(/[\s-]+/g, '_') : k;
        return SYMBOL_NAMES[n] || n; }).filter(Boolean);
      if (raw === '+' || raw.endsWith('++')) names.push('plus');
      const mods = { ctrl: '^', control: '^', alt: '%', option: '%',
        opt: '%', shift: '+', left_ctrl: '^', right_ctrl: '^',
        left_alt: '%', right_alt: '%', left_shift: '+', right_shift: '+',
        lshift: '+', rshift: '+', lctrl: '^', rctrl: '^', lalt: '%',
        ralt: '%', alt_gr: '%', shift_left: '+', shift_right: '+',
        ctrl_left: '^', ctrl_right: '^', alt_left: '%', alt_right: '%' };
      const special = { enter: '{ENTER}', return: '{ENTER}', tab: '{TAB}',
        escape: '{ESC}', esc: '{ESC}', backspace: '{BACKSPACE}',
        delete: '{DELETE}', space: ' ', up: '{UP}', down: '{DOWN}',
        left: '{LEFT}', right: '{RIGHT}', home: '{HOME}', end: '{END}',
        pageup: '{PGUP}', pagedown: '{PGDN}', page_up: '{PGUP}',
        page_down: '{PGDN}', pgdn: '{PGDN}', pgup: '{PGUP}', del: '{DELETE}',
        ins: '{INSERT}', insert: '{INSERT}', spacebar: ' ', space_bar: ' ',
        forward_delete: '{DELETE}', back_space: '{BACKSPACE}',
        capslock: '{CAPSLOCK}', caps_lock: '{CAPSLOCK}',
        printscreen: '{PRTSC}', print_screen: '{PRTSC}', prtsc: '{PRTSC}',
        caps: '{CAPSLOCK}',
        numlock: '{NUMLOCK}', num_lock: '{NUMLOCK}',
        scrolllock: '{SCROLLLOCK}', pause: '{BREAK}', break: '{BREAK}',
        numpad_decimal: '.', numpad_enter: '{ENTER}', numpad_plus: '{+}',
        numpad_minus: '-', numpad_multiply: '*', numpad_divide: '/',
        kp_add: '{+}', kp_plus: '{+}', numpad_add: '{+}', kp_subtract: '-',
        kp_minus: '-', numpad_subtract: '-', kp_multiply: '*',
        kp_divide: '/', kp_decimal: '.', kp_enter: '{ENTER}',
        kp_equal: '{=}', numpad_equal: '{=}',
        arrow_up: '{UP}', arrow_down: '{DOWN}',
        arrow_left: '{LEFT}', arrow_right: '{RIGHT}',
        minus: '-', equal: '=', equals: '=', comma: ',', period: '.',
        slash: '/', semicolon: ';', apostrophe: "'", grave: '`',
        backslash: '\\', bracketleft: '{[}', bracketright: '{]}', plus: '{+}',
        '-': '-', '=': '=', ',': ',', '.': '.', '/': '/', ';': ';',
        "'": "'", '`': '`', '\\': '\\', '[': '{[}', ']': '{]}' };
      for (let i = 1; i <= 16; i++) special['f' + i] = '{F' + i + '}'; // SendKeys stops at F16
      // SendKeys has no numpad codes; the digit is the same keystroke.
      for (let i = 0; i <= 9; i++)
        special['numpad' + i] = special['numpad_' + i] =
          special['kp_' + i] = special['kp' + i] = '' + i;
      let prefix = '', key = null;
      for (const n of names) {
        if (mods[n]) { if (!prefix.includes(mods[n])) prefix += mods[n]; } // ^^ is not ctrl
        else if (['cmd','win','super','meta','command'].includes(n))
          throw new Error('win key not supported via MCP hotkey on Windows');
        else if (key) throw new Error('unknown key in "' + keys + '"');
        else key = special[n] || (SHIFTED[n] ? '{' + n + '}' : null) ||
          (/^[a-z0-9]$/.test(n) ? n : null); // ctrl+! types ctrl+shift+1
      }
      if (!key) throw new Error('unknown key in "' + keys + '"');
      const script = `Add-Type -AssemblyName System.Windows.Forms;
        [System.Windows.Forms.SendKeys]::SendWait('${prefix}${key.replace(/'/g, "''")}')`;
      if (await ps(script) === null) throw new Error('hotkey failed via PowerShell');
      return 'pressed ' + keys;
    },
    async observe() {
      const [title, shot] = await Promise.all([
        ps(`Add-Type @"
          using System; using System.Runtime.InteropServices; using System.Text;
          public class W { [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
            [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n); }
"@; $s=New-Object System.Text.StringBuilder 256;
          [void][W]::GetWindowText([W]::GetForegroundWindow(),$s,256); $s.ToString()`),
        screenshot().catch((e) => ({ error: e.message })),
      ]);
      const text = 'Active window: ' + (String(title || '').trim() || 'unknown') +
        (shot.error ? '\nScreenshot unavailable: ' + shot.error : '');
      return { text, data: shot.data, mimeType: shot.mimeType };
    },
  };
}

function pickDriver() {
  if (process.env.SKYGLIDE_MCP_FAKE === '1') return fakeDriver();
  if (process.platform === 'darwin') return macDriver();
  if (process.platform === 'win32') return windowsDriver();
  return linuxDriver();
}

module.exports = { pickDriver, clamp999, FAKE_PNG, keyCombo };
