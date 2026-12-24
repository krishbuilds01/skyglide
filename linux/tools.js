// Pure xdotool command generation for Skyglide Linux, kept separate so it
// can be unit-tested without Electron or an X server. Input is X11-first:
// xdotool cannot drive native Wayland windows (use an X11 session, or
// ydotool with its daemon — see README).
const KEY = { enter: 'Return', return: 'Return', tab: 'Tab', escape: 'Escape', esc: 'Escape',
  backspace: 'BackSpace', delete: 'Delete', space: 'space', up: 'Up', down: 'Down',
  left: 'Left', right: 'Right', home: 'Home', end: 'End', pageup: 'Prior', pagedown: 'Next',
  insert: 'Insert', ctrl: 'ctrl', control: 'ctrl', alt: 'alt', shift: 'shift',
  win: 'super', cmd: 'super', super: 'super', meta: 'super',
  command: 'super', option: 'alt', opt: 'alt',
  page_down: 'Next', page_up: 'Prior', pgdn: 'Next', pgup: 'Prior',
  del: 'Delete', ins: 'Insert', spacebar: 'space', space_bar: 'space',
  forward_delete: 'Delete', forwarddelete: 'Delete', back_space: 'BackSpace',
  caps_lock: 'Caps_Lock', capslock: 'Caps_Lock',
  arrow_up: 'Up', arrow_down: 'Down', arrow_left: 'Left', arrow_right: 'Right',
  volume_up: 'XF86AudioRaiseVolume', volume_down: 'XF86AudioLowerVolume',
  mute: 'XF86AudioMute', play_pause: 'XF86AudioPlay', next_track: 'XF86AudioNext',
  previous_track: 'XF86AudioPrev', brightness_up: 'XF86MonBrightnessUp',
  brightness_down: 'XF86MonBrightnessDown',
  // Same spellings system_key accepts, via press_key/hotkey too.
  volumeup: 'XF86AudioRaiseVolume', vol_up: 'XF86AudioRaiseVolume',
  volumedown: 'XF86AudioLowerVolume', vol_down: 'XF86AudioLowerVolume',
  playpause: 'XF86AudioPlay', play: 'XF86AudioPlay',
  nexttrack: 'XF86AudioNext', prev_track: 'XF86AudioPrev',
  previoustrack: 'XF86AudioPrev', brightnessup: 'XF86MonBrightnessUp',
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
  minus: 'minus', equal: 'equal', equals: 'equal', plus: 'plus',
  comma: 'comma', period: 'period', slash: 'slash', semicolon: 'semicolon',
  apostrophe: 'apostrophe', grave: 'grave', backslash: 'backslash',
  bracketleft: 'bracketleft', bracketright: 'bracketright',
  printscreen: 'Print', print_screen: 'Print', sysrq: 'Print',
  numlock: 'Num_Lock', num_lock: 'Num_Lock',
  scrolllock: 'Scroll_Lock', scroll_lock: 'Scroll_Lock',
  pause: 'Pause', menu: 'Menu',
  '-': 'minus', '=': 'equal', ',': 'comma', '.': 'period', '/': 'slash',
  ';': 'semicolon', "'": 'apostrophe', '`': 'grave', '\\': 'backslash',
  '[': 'bracketleft', ']': 'bracketright' };
for (let i = 1; i <= 24; i++) KEY['f' + i] = 'F' + i; // F13+ are real keys (macro pads)
for (let i = 0; i <= 9; i++)
  KEY['numpad' + i] = KEY['numpad_' + i] = KEY['kp_' + i] = KEY['kp' + i] = 'KP_' + i;
// "media_play_pause" / "left_alt" / "right_ctrl" spellings people use.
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
// XF86 system keys people name (zoom/search/wifi/lock/...): evdev
// codes from linux/input-event-codes.h, keysyms XF86* standard.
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
// Shifted symbols are shift+base on a US layout (Mac Keys.shifted parity):
// xdotool key 'ctrl+!' silently ignores the '!' and presses ctrl alone.
const SHIFTED = { '!': '1', '@': '2', '#': '3', '$': '4', '%': '5', '^': '6',
  '&': '7', '*': '8', '(': '9', ')': '0', '_': '-', '{': '[', '}': ']',
  '|': '\\', ':': ';', '"': "'", '<': ',', '>': '.', '?': '/', '~': '`' };

// "page down" / "page-down" / "arrow left" is how people (and Mac,
// which strips spaces) name keys; one spelling per key here too.
// A lone '-' is the minus key, never a separator.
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
const keyName = (k) => k.length > 1 ? k.replace(/[\s-]+/g, '_') : k;
const keyNames = (keys) => String(keys || '').trim().toLowerCase()
  .split('+').map((k) => { const n = keyName(k.trim());
    return SYMBOL_NAMES[n] || n; });

// "ctrl+shift+t" -> "ctrl+shift+t" (xdotool key syntax), null if unknown.
function keyCombo(keys) {
  const text = String(keys || '').trim().toLowerCase();
  const names = keyNames(keys);
  // "ctrl++" is ctrl+plus; "ctrl+" alone is a typo, not ctrl by itself.
  if (text === '+' || text.endsWith('++')) names.splice(names.length - 2, 2, 'plus');
  if (!names.length || names.some((k) => !k)) return null;
  // "ctrl+!" / "ctrl+shift+!" both mean ctrl+shift+1; add shift once.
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

// Model coordinates are 0-999 across the display; xdotool wants pixels.
function toPx(v, offset, size) {
  return offset + Math.round(Math.min(999, Math.max(0, v || 0)) / 999 * (size - 1));
}

// xdotool argv gliding through steps (perf.glideSteps) in ONE run:
// mousemove + sleep per step, click on arrival, no sleep after the last
// step. Without steps it is the old single teleport.
function glideArgs(x, y, steps) {
  if (!Array.isArray(steps) || !steps.length) return ['mousemove', String(x), String(y)];
  const args = [];
  steps.forEach((st, i) => {
    args.push('mousemove', String(st.x), String(st.y));
    if (i < steps.length - 1)
      args.push('sleep', String(Math.max(1, steps[i + 1].atMs - st.atMs) / 1000));
  });
  return args;
}

// xdotool argv for a click at pixel x,y. Buttons: 1 left, 2 middle, 3 right,
// 4/5 wheel up/down, 6/7 wheel left/right.
function clickArgs(x, y, button, clicks, steps) {
  const args = glideArgs(x, y, steps);
  const n = Math.min(3, Math.max(1, Math.round(clicks) || 1));
  for (let i = 0; i < n; i++) args.push('click', String(button));
  return args;
}

function scrollArgs(x, y, direction, amount, steps) {
  const btn = { up: 4, down: 5, left: 6, right: 7 }[String(direction).toLowerCase()] || 5;
  // amount is points (~500 = half a screen); one wheel notch is ~40 points.
  const notches = Math.max(1, Math.min(50, Math.round((amount > 0 ? amount : 500) / 40)));
  return [...glideArgs(x, y, steps), 'click', '--repeat', String(notches), '--delay', '10', String(btn)];
}

// Tile regions for a work area, same layouts as Mac/Windows.
function regions(layout, wa) {
  layout = String(layout || '').trim().toLowerCase().replace(/[\s-]+/g, '_')
    .replace(/_(?:of_)?(?:the_)?(?:screen|window|corner)$/, ''); // perf.js parity
  layout = { quarters: 'quadrants', grid: 'quadrants', '2x2': 'quadrants',
    split: 'halves', maximize: 'full', maximise: 'full', maximized: 'full',
    fullscreen: 'full', full_screen: 'full',
    topleft: 'top_left', topright: 'top_right',
    bottomleft: 'bottom_left', bottomright: 'bottom_right',
    left_half: 'left', half_left: 'left', right_half: 'right',
    half_right: 'right', top_half: 'top', half_top: 'top',
    bottom_half: 'bottom', half_bottom: 'bottom',
    third_left: 'left_third', third_center: 'center_third',
    centre_third: 'center_third', third_right: 'right_third',
    two_thirds_left: 'left_two_thirds',
    two_thirds_right: 'right_two_thirds',
    // "put it in the center" / "top third" / "upper left" is how
    // people say it; rejecting it burned a turn teaching the names.
    centre: 'center', middle: 'center', centered: 'center',
    centred: 'center', upper_left: 'top_left', upper_right: 'top_right',
    lower_left: 'bottom_left', lower_right: 'bottom_right',
    top_left_quarter: 'top_left', top_right_quarter: 'top_right',
    bottom_left_quarter: 'bottom_left',
    bottom_right_quarter: 'bottom_right',
    // Compass names people use for corners/halves.
    north: 'top', south: 'bottom', east: 'right', west: 'left',
    upper: 'top', lower: 'bottom',
    nw: 'top_left', ne: 'top_right', sw: 'bottom_left', se: 'bottom_right',
    north_west: 'top_left', north_east: 'top_right',
    south_west: 'bottom_left', south_east: 'bottom_right',
    northwest: 'top_left', northeast: 'top_right',
    southwest: 'bottom_left', southeast: 'bottom_right',
    // "left 2/3" / "right 1/3" (shared/perf.js parity — Linux missed
    // these and northwest/top_two_thirds, so tile failed only here).
    'left_2/3': 'left_two_thirds', 'right_2/3': 'right_two_thirds',
    'left_1/3': 'left_third', 'center_1/3': 'center_third',
    'centre_1/3': 'center_third', 'right_1/3': 'right_third',
    'top_1/3': 'top_third', 'bottom_1/3': 'bottom_third',
    'top_2/3': 'top_two_thirds', 'bottom_2/3': 'bottom_two_thirds',
    left_quarter: 'left_1/4', right_quarter: 'right_1/4',
    top_quarter: 'top_1/4', bottom_quarter: 'bottom_1/4',
    left_three_quarters: 'left_3/4', right_three_quarters: 'right_3/4',
    top_three_quarters: 'top_3/4', bottom_three_quarters: 'bottom_3/4',
    left_side: 'left', right_side: 'right', top_side: 'top',
    bottom_side: 'bottom', center_half: 'center', middle_half: 'center',
    centre_half: 'center', entire_screen: 'full', whole_screen: 'full',
    upper_half: 'top', lower_half: 'bottom',
    left_column: 'left', right_column: 'right',
    first_third: 'left_third', second_third: 'center_third',
    third_third: 'right_third', last_third: 'right_third',
    left_one_third: 'left_third', right_one_third: 'right_third',
    center_one_third: 'center_third', centre_one_third: 'center_third',
    side_by_side: 'halves', '2_columns': 'halves',
    two_columns: 'halves', '3_columns': 'thirds',
    three_columns: 'thirds', '2_rows': 'rows', two_rows: 'rows',
    stacked: 'rows', vertical_halves: 'halves', whole: 'full',
    entire: 'full',
    horizontal_halves: 'rows', whole_window: 'full',
    entire_window: 'full', full_window: 'full',
    maximize_window: 'full', maximise_window: 'full',
    top_centre: 'top_center', top_middle: 'top_center',
    bottom_centre: 'bottom_center', bottom_middle: 'bottom_center',
    left_centre: 'left_center', left_middle: 'left_center',
    right_centre: 'right_center', right_middle: 'right_center',
    leftmost_third: 'left_third', rightmost_third: 'right_third',
    split_screen_left: 'left', split_screen_right: 'right',
    half_screen_left: 'left', half_screen_right: 'right',
    quarter_screen_top_left: 'top_left',
    quarter_screen_top_right: 'top_right',
    quarter_screen_bottom_left: 'bottom_left',
    quarter_screen_bottom_right: 'bottom_right',
    left_edge: 'left', right_edge: 'right', top_edge: 'top',
    bottom_edge: 'bottom', upper_third: 'top_third',
    lower_third: 'bottom_third', middle_row: 'middle_third',
    center_row: 'middle_third', centre_row: 'middle_third',
    first_column: 'left_third', second_column: 'center_third',
    third_column: 'right_third', first_row: 'top_third',
    second_row: 'middle_third', third_row: 'bottom_third',
    grid_2x2: 'quadrants', four_corners: 'quadrants', columns: 'thirds',
    vertical_split: 'halves', horizontal_split: 'rows',
    split_vertically: 'halves', split_horizontally: 'rows',
    left_and_right: 'halves', top_and_bottom: 'rows',
    main_left: 'left_two_thirds', main_right: 'right_two_thirds',
    big_left: 'left_two_thirds', big_right: 'right_two_thirds',
    small_left: 'left_third', small_right: 'right_third',
    'center_50%': 'center', 'middle_50%': 'center', 'centre_50%': 'center',
    center_half_width: 'center', half_width_center: 'center',
    full_height_left: 'left', full_height_right: 'right',
    full_width_top: 'top', full_width_bottom: 'bottom',
    picture_in_picture: 'pip', small_corner: 'pip',
    bottom_right_small: 'pip',
    }[layout] || layout;
  // "left 40%" / "left 1/4" ultrawide split (perf.js parity).
  const pct = layout.match(/^(left|right|top|bottom)_(\d{1,3})(%|_percent)$/) ||
    (() => { const m =
        layout.match(/^(\d{1,3})(%|_percent)_(left|right|top|bottom)$/);
        return m && [m[0], m[3], m[1], m[2]]; })();
  const frac = layout.match(/^(left|right|top|bottom)_(\d)\/(\d)$/) ||
    (() => { const m = layout.match(/^(\d)\/(\d)_(left|right|top|bottom)$/);
      return m && [m[0], m[3], m[1], m[2]]; })();
  const share = pct ? +pct[2] / 100
    : frac && +frac[3] > 0 ? +frac[2] / +frac[3] : null;
  if (share != null) {
    if (!(share > 0 && share < 1)) return null;
    const side = (pct || frac)[1];
    const w = Math.floor(wa.width * share), h = Math.floor(wa.height * share);
    return side === 'left' ? [[wa.x, wa.y, w, wa.height]]
      : side === 'right' ? [[wa.x + wa.width - w, wa.y, w, wa.height]]
      : side === 'top' ? [[wa.x, wa.y, wa.width, h]]
      : [[wa.x, wa.y + wa.height - h, wa.width, h]];
  }
  const hw = Math.floor(wa.width / 2), hh = Math.floor(wa.height / 2);
  const tw = Math.floor(wa.width / 3), th = Math.floor(wa.height / 3);
  const rw = wa.width - hw, rh = wa.height - hh; // odd sizes: no 1px gap
  const tl = [wa.x, wa.y, hw, hh], tr = [wa.x + hw, wa.y, rw, hh];
  const bl = [wa.x, wa.y + hh, hw, rh], br = [wa.x + hw, wa.y + hh, rw, rh];
  return {
    quadrants: [tl, tr, bl, br],
    rows: [[wa.x, wa.y, wa.width, hh], [wa.x, wa.y + hh, wa.width, rh]],
    top_center: [[wa.x + Math.floor(hw / 2), wa.y, hw, hh]],
    bottom_center: [[wa.x + Math.floor(hw / 2), wa.y + hh, hw, hh]],
    left_center: [[wa.x, wa.y + Math.floor(hh / 2), hw, hh]],
    right_center: [[wa.x + hw, wa.y + Math.floor(hh / 2), rw, hh]],
    halves: [[wa.x, wa.y, hw, wa.height], [wa.x + hw, wa.y, rw, wa.height]],
    left: [[wa.x, wa.y, hw, wa.height]], right: [[wa.x + hw, wa.y, rw, wa.height]],
    top: [[wa.x, wa.y, wa.width, hh]], bottom: [[wa.x, wa.y + hh, wa.width, rh]],
    top_left: [tl], top_right: [tr], bottom_left: [bl], bottom_right: [br],
    thirds: [[wa.x, wa.y, tw, wa.height],
      [wa.x + tw, wa.y, tw, wa.height],
      [wa.x + 2 * tw, wa.y, wa.width - 2 * tw, wa.height]],
    left_third: [[wa.x, wa.y, tw, wa.height]],
    center_third: [[wa.x + tw, wa.y, tw, wa.height]],
    right_third: [[wa.x + 2 * tw, wa.y, wa.width - 2 * tw, wa.height]],
    left_two_thirds: [[wa.x, wa.y, 2 * tw, wa.height]],
    right_two_thirds: [[wa.x + tw, wa.y, wa.width - tw, wa.height]],
    top_third: [[wa.x, wa.y, wa.width, th]],
    middle_third: [[wa.x, wa.y + th, wa.width, th]],
    bottom_third: [[wa.x, wa.y + 2 * th, wa.width, wa.height - 2 * th]],
    top_two_thirds: [[wa.x, wa.y, wa.width, 2 * th]],
    bottom_two_thirds: [[wa.x, wa.y + th, wa.width, wa.height - th]],
    pip: [[wa.x + wa.width - Math.floor(wa.width / 4),
      wa.y + wa.height - Math.floor(wa.height / 4),
      Math.floor(wa.width / 4), Math.floor(wa.height / 4)]],
    // Centered half-size window (Rectangle-style "center").
    center: [[wa.x + Math.floor(hw / 2), wa.y + Math.floor(hh / 2),
      hw, hh]],
    full: [[wa.x, wa.y, wa.width, wa.height]],
  }[layout] || null;
}

// Parse one local-model reply into {say, tools, done}. Models wrap JSON in
// prose or code fences; take the outermost {...} and validate tool shapes.
function parseLocalReply(text) {
  // Prose may contain braces before/after the JSON. Balanced-brace scan
  // (string-aware) from each '{': the old try-every-{start,end} pair was
  // quadratic — 2000 braces froze the panel >30 s on a looping model.
  const str = String(text || '').slice(0, 65536);
  let j = null;
  for (let start = str.indexOf('{'), tries = 0;
       start >= 0 && !j && tries < 24;
       start = str.indexOf('{', start + 1), tries++) {
    let depth = 0, inStr = false, esc = false, end = -1;
    for (let i = start; i < str.length; i++) {
      const c = str[i];
      if (inStr) {
        if (esc) esc = false;
        else if (c === '\\') esc = true;
        else if (c === '"') inStr = false;
      } else if (c === '"') inStr = true;
      else if (c === '{') depth++;
      else if (c === '}' && --depth === 0) { end = i; break; }
    }
    if (end < 0) continue;
    try {
      const cand = JSON.parse(str.slice(start, end + 1));
      if (cand && typeof cand === 'object' && !Array.isArray(cand) &&
          ('tools' in cand || 'say' in cand || 'done' in cand)) j = cand;
    } catch {}
  }
  if (!j) return null;
  // Cap the batch: a looping model returning 500 tools would run them all.
  const tools = Array.isArray(j.tools) ? j.tools
    .filter((t) => t && typeof t.name === 'string' && t.name.trim()).slice(0, 20)
    .map((t) => ({ name: t.name.trim().toLowerCase(),
      args: (t.args && typeof t.args === 'object' && !Array.isArray(t.args)) ? t.args : {} })) : [];
  // done:"false" is truthy in JS and ended tasks the model meant to
  // continue; only a real true (or the string "true") is done.
  return { say: typeof j.say === 'string' ? j.say.trim().slice(0, 1000) : '', tools,
    done: j.done === true || j.done === 'true' };
}

// AT-SPI helper output (absolute px centres) -> 0-999 controls on this
// display. Off-display and duplicate label+spot entries are dropped;
// exact AT-SPI labels beat OmniParser icon guesses in click_named.
function atspiControls(list, bounds) {
  const out = [], seen = new Set();
  for (const c of Array.isArray(list) ? list : []) {
    const label = String(c?.label || '').replace(/\s+/g, ' ').trim();
    if (!label || !Number.isFinite(c.x) || !Number.isFinite(c.y)) continue;
    // Exact centre: (size-1) denominator like toPx, and a centre off this
    // display is dropped, never clamped onto its edge. Zero-size bounds
    // yield NaN, which fails the range checks.
    const x = Math.round((c.x - bounds.x) / (bounds.width - 1) * 999);
    const y = Math.round((c.y - bounds.y) / (bounds.height - 1) * 999);
    if (!(x >= 0 && x <= 999 && y >= 0 && y <= 999) ||
        c.x < bounds.x - 0.5 || c.x > bounds.x + bounds.width - 0.5 ||
        c.y < bounds.y - 0.5 || c.y > bounds.y + bounds.height - 0.5) continue;
    const key = label.toLowerCase() + '@' + x + ',' + y;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({ label: label.slice(0, 80), role: String(c.role || '').replace(/\s+/g, ' ').trim().slice(0, 30), x, y });
    if (out.length >= 60) break;
  }
  return out;
}

// Wayland input via ydotool (daemon + /dev/uinput): xdotool cannot drive
// native Wayland windows. Syntax per ydotool(1): mousemove -a x y,
// click 0xC0/0xC1/0xC2 (left/right/middle), key <evdev>:1 <evdev>:0.
function isWayland(env) {
  return !!env && (env.XDG_SESSION_TYPE === 'wayland' || !!env.WAYLAND_DISPLAY);
}
const ydMove = (x, y) => ['mousemove', '-a', String(x), String(y)];
function ydClickSeq(x, y, button, clicks, steps) {
  const code = { 1: '0xC0', 2: '0xC2', 3: '0xC1' }[button] || '0xC0';
  // Each ydotool step is its own spawn, so callers cap the step count;
  // the last step is the exact target and the click follows at once.
  const moves = Array.isArray(steps) && steps.length
    ? steps.map((st) => ydMove(st.x, st.y)) : [ydMove(x, y)];
  return [...moves, ['click', '-r', String(Math.max(1, clicks || 1)), code]];
}
const EVDEV = { escape: 1, esc: 1, tab: 15, enter: 28, return: 28, ctrl: 29,
  control: 29, shift: 42, alt: 56, space: 57, backspace: 14, delete: 111,
  up: 103, down: 108, left: 105, right: 106, home: 102, end: 107,
  pageup: 104, pagedown: 109, page_up: 104, page_down: 109, insert: 110,
  pgdn: 109, pgup: 104, del: 111, ins: 110, spacebar: 57, space_bar: 57,
  forward_delete: 111, forwarddelete: 111, back_space: 14,
  caps_lock: 58, capslock: 58,
  super: 125, win: 125, cmd: 125, meta: 125, command: 125, option: 56, opt: 56,
  arrow_up: 103, arrow_down: 108, arrow_left: 105, arrow_right: 106,
  minus: 12, equal: 13, plus: 13, comma: 51, period: 52, slash: 53,
  semicolon: 39, apostrophe: 40, grave: 41, backslash: 43,
  bracketleft: 26, bracketright: 27, '-': 12, '=': 13, ',': 51, '.': 52,
  '/': 53, ';': 39, "'": 40, '`': 41, '\\': 43, '[': 26, ']': 27,
  volume_up: 115, volume_down: 114,
  mute: 113, play_pause: 164, next_track: 163, previous_track: 165,
  brightness_up: 225, brightness_down: 224,
  volumeup: 115, vol_up: 115, volumedown: 114, vol_down: 114,
  playpause: 164, play: 164, nexttrack: 163, prev_track: 165,
  previoustrack: 165, brightnessup: 225, brightnessdown: 224, break: 119,
  numpad_decimal: 83, numpad_enter: 96, numpad_plus: 78,
  numpad_minus: 74, numpad_multiply: 55, numpad_divide: 98,
  kp_add: 78, kp_plus: 78, numpad_add: 78, kp_subtract: 74,
  kp_minus: 74, numpad_subtract: 74, kp_multiply: 55, kp_divide: 98,
  kp_decimal: 83, kp_enter: 96, kp_equal: 117, numpad_equal: 117,
  volume_mute: 113, media_play: 164,
  media_stop: 166, media_next: 163, media_previous: 165,
  media_prev: 165, media_pause: 119, stop_media: 166,
  browser_back: 158, browser_forward: 159, browser_refresh: 173,
  browser_search: 217, browser_home: 172, browser_stop: 128,
  mic_mute: 248, backtick: 41,
  printscreen: 99, print_screen: 99, sysrq: 99, numlock: 69, num_lock: 69,
  scrolllock: 70, scroll_lock: 70, pause: 119, menu: 139 };
'1234567890'.split('').forEach((c, i) => { EVDEV[c] = i + 2; });
for (const [row, start] of [['qwertyuiop', 16], ['asdfghjkl', 30], ['zxcvbnm', 44]])
  row.split('').forEach((c, i) => { EVDEV[c] = start + i; });
for (let i = 1; i <= 24; i++) EVDEV['f' + i] = i <= 10 ? 58 + i : i <= 12 ? 76 + i : 170 + i; // F13=183
[82, 79, 80, 81, 75, 76, 77, 71, 72, 73].forEach((c, i) => {
  EVDEV['numpad' + i] = EVDEV['numpad_' + i] =
    EVDEV['kp_' + i] = EVDEV['kp' + i] = c; });
EVDEV.media_play_pause = 164;
EVDEV.left_alt = 56; EVDEV.right_alt = 100;
EVDEV.left_ctrl = 29; EVDEV.right_ctrl = 97;
EVDEV.left_shift = 42; EVDEV.right_shift = 54;
EVDEV.left_super = 125; EVDEV.right_super = 126;
EVDEV.altgr = 100; EVDEV.left_option = 56; EVDEV.right_option = 100;
EVDEV.left_command = 125; EVDEV.right_command = 126;
EVDEV.left_win = 125; EVDEV.right_win = 126;
EVDEV.left_meta = 125; EVDEV.right_meta = 126;
EVDEV.left_control = 29; EVDEV.right_control = 97;
EVDEV.context_menu = 139; EVDEV.apps = 139;
EVDEV.calculator = 140; EVDEV.mail = 155; EVDEV.browser = 150;
EVDEV.search_key = 217; EVDEV.favorites = 156; EVDEV.sleep = 142;
EVDEV.numpad_period = 83; EVDEV.kp_period = 83;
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
  EVDEV[a] = EVDEV[b];
EVDEV.compose = 127; EVDEV.multi_key = 127;
EVDEV.zoom_in = 418;
EVDEV.zoom_out = 419;
EVDEV.zoom_reset = 420;
EVDEV.search = 217;
EVDEV.wake = 143;
EVDEV.wake_up = 143;
EVDEV.power = 116;
EVDEV.eject = 161;
EVDEV.open = 134;
EVDEV.close = 206;
EVDEV.new = 181;
EVDEV.save = 234;
EVDEV.undo = 131;
EVDEV.redo = 182;
EVDEV.cut = 137;
EVDEV.copy = 133;
EVDEV.paste = 135;
EVDEV.wifi = 238;
EVDEV.bluetooth = 237;
EVDEV.airplane_mode = 247;
EVDEV.lock = 152;
EVDEV.help = 138;
EVDEV.find = 136;
EVDEV.print = 210;
EVDEV.fullscreen = 372;
EVDEV.screenshot = 99;
EVDEV.camera = 212;
EVDEV.display = 227;
EVDEV.touchpad = 530;
EVDEV.kbd_brightness_up = 230;
EVDEV.kbd_brightness_down = 229;
EVDEV.rotate = 153;
EVDEV.task_view = 204;
EVDEV.show_desktop = 204;
EVDEV.documents = 235;
EVDEV.music = 226;
EVDEV.video = 393;
EVDEV.shop = 221;
EVDEV.messenger = 430;
EVDEV.news = 427;
EVDEV.suspend = 205;
EVDEV.logout = 433;
EVDEV.battery = 236;
EVDEV.record = 167;
EVDEV.rewind = 168;
EVDEV.fast_forward = 208;
EVDEV.channel_up = 402;
EVDEV.channel_down = 403;
EVDEV.computer = 157;
EVDEV.bookmarks = 156;
EVDEV.home_page = 172;
EVDEV.back = 158;
EVDEV.forward = 159;
EVDEV.refresh = 173;
EVDEV.stop = 128;
EVDEV.exit = 174;
EVDEV.edit = 176;
EVDEV.cancel = 223;
EVDEV.media = 226;
EVDEV.file = 144;
EVDEV.calendar = 397;
EVDEV.emoji = 585;
EVDEV.dictate = 586;
EVDEV.do_not_disturb = 591;
// "ctrl+shift+t" -> ydotool key argv, null if a key has no evdev code.
function ydKeyArgs(keys) {
  const text = String(keys || '').trim().toLowerCase();
  const names = keyNames(keys);
  if (text === '+' || text.endsWith('++')) names.splice(names.length - 2, 2, 'plus');
  // plus/shifted symbols need a real shift press: EVDEV plus==equal, so
  // "ctrl++" used to send ctrl+= and "ctrl+!" was rejected outright.
  const expanded = names.flatMap((k) => k === 'plus' || SHIFTED[k]
    ? (names.includes('shift') ? [SHIFTED[k] || '='] : ['shift', SHIFTED[k] || '='])
    : [k]);
  if (!expanded.length || expanded.some((k) => !EVDEV[k])) return null;
  const codes = expanded.map((k) => EVDEV[k]);
  // "a+b" / "ctrl+ctrl+c" are typos, not combos (keyCombo/Windows reject).
  const mods = [29, 42, 56, 125, 97, 100, 54, 126];
  if (codes.filter((c) => !mods.includes(c)).length > 1) return null;
  if (new Set(codes).size !== codes.length) return null;
  return ['key', ...codes.map((c) => c + ':1'),
    ...codes.reverse().map((c) => c + ':0')];
}
// Hold/release one key (key_down/key_up): evdev code with :1 or :0 only.
function ydHoldArgs(keys, down) {
  const text = String(keys || '').trim().toLowerCase();
  const raw = keyNames(keys);
  if (text === '+' || text.endsWith('++')) raw.splice(raw.length - 2, 2, 'plus');
  const names = raw.flatMap((k) => k === 'plus' || SHIFTED[k]
    ? (raw.includes('shift') ? [SHIFTED[k] || '='] : ['shift', SHIFTED[k] || '='])
    : [k]);
  if (!names.length || names.some((k) => !EVDEV[k])) return null;
  const codes = names.map((k) => EVDEV[k]);
  return ['key', ...(down ? codes : codes.reverse()).map((c) => c + (down ? ':1' : ':0'))];
}
// Repeat a key N times in ONE ydotool spawn: hotkey times / system_key /
// undo-backspace used to spawn ydotool per press (10000 for a long undo).
function ydRepeatArgs(keys, times) {
  const once = ydKeyArgs(keys);
  if (!once) return null;
  const n = Math.min(10000, Math.max(1, Math.round(times) || 1));
  const codes = once.slice(1);
  return ['key', ...Array.from({ length: n }, () => codes).flat()];
}
// Scroll has no reliable ydotool wheel unit across versions; page keys
// are predictable. amount ~500 points = one page.
function ydScrollSeq(direction, amount) {
  const pages = Math.max(1, Math.min(10, Math.round((amount || 500) / 500)));
  direction = String(direction).toLowerCase();
  const key = { down: 'pagedown', up: 'pageup', right: 'right', left: 'left' }[direction];
  if (!key) return null;
  return Array.from({ length: direction === 'left' || direction === 'right' ? pages * 5 : pages },
    () => ydKeyArgs(key));
}

// Ollama speaks /api/chat; everything else is OpenAI-compatible. A custom
// Ollama port works by ending the URL in /api. Port/path parsed for real:
// "includes 11434" matched any URL containing those digits anywhere.
function isOllama(base) {
  try { const u = new URL(String(base || ''));
    return u.port === '11434' || u.pathname.replace(/\/$/, '').endsWith('/api');
  } catch { return String(base || '').endsWith('/api'); }
}

// "ctrl+shift" as a hotkey presses nothing and reported "pressed";
// key_down may hold modifiers alone, hotkey/press_key may not.
const MODIFIERS = new Set(['ctrl', 'control', 'alt', 'shift', 'win', 'cmd',
  'super', 'meta', 'command', 'option', 'opt', 'fn',
  'left_alt', 'right_alt', 'left_ctrl', 'right_ctrl',
  'left_shift', 'right_shift', 'left_super', 'right_super',
  'altgr', 'left_option', 'right_option', 'left_command',
  'right_command', 'left_win', 'right_win', 'left_meta', 'right_meta',
  'left_control', 'right_control', 'lshift', 'rshift', 'lctrl', 'rctrl',
  'lalt', 'ralt', 'lsuper', 'rsuper', 'lwin', 'rwin', 'alt_gr',
  'shift_left', 'shift_right', 'ctrl_left', 'ctrl_right', 'alt_left',
  'alt_right', 'super_left', 'super_right', 'iso_level3_shift']);
function modifierOnly(keys) {
  const text = String(keys || '').trim().toLowerCase();
  // "ctrl++" is ctrl+plus (zoom in), not modifiers alone: the empty
  // split piece used to vanish and the hotkey was refused.
  if (text === '+' || text.endsWith('++')) return false;
  const names = keyNames(keys).filter(Boolean);
  return names.length > 0 && names.every((k) => MODIFIERS.has(k));
}

module.exports = { KEY, keyCombo, modifierOnly, isOllama, toPx, glideArgs, clickArgs, scrollArgs, regions, parseLocalReply,
  atspiControls, isWayland, ydMove, ydClickSeq, ydKeyArgs, ydHoldArgs, ydRepeatArgs, ydScrollSeq };
