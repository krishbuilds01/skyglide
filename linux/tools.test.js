const { test } = require('node:test');
const assert = require('node:assert');
const { keyCombo, toPx, glideArgs, clickArgs, scrollArgs, regions, parseLocalReply,
  atspiControls, isWayland, isOllama, ydClickSeq, ydKeyArgs, ydHoldArgs, ydScrollSeq } = require('./tools');

test('keyCombo maps names to xdotool syntax', () => {
  assert.equal(keyCombo('ctrl+shift+t'), 'ctrl+shift+t');
  assert.equal(keyCombo('cmd+l'), 'super+l');
  assert.equal(keyCombo('enter'), 'Return');
  assert.equal(keyCombo('f5'), 'F5');
  assert.equal(keyCombo('banana'), null);
  assert.equal(keyCombo('a+b'), null); // two plain keys is a typo
  assert.equal(keyCombo('ctrl+ctrl+c'), null);
  assert.equal(keyCombo('ctrl+plus'), 'ctrl+plus');
  assert.equal(keyCombo('prtsc'), 'Print');
  assert.equal(keyCombo('caps'), 'Caps_Lock');
  assert.equal(keyCombo('lshift'), 'Shift_L');
  assert.equal(keyCombo('shift_left'), 'Shift_L');
  assert.equal(keyCombo('alt_gr'), 'Alt_R');
  assert.equal(keyCombo('compose'), 'Multi_key');
  assert.equal(keyCombo('lctrl+c'), 'Control_L+c');
  assert.equal(keyCombo('shift+5'), 'shift+5');
  assert.equal(keyCombo(''), null);
});

test('toPx maps 0-999 onto a display with offset', () => {
  assert.equal(toPx(0, 0, 1920), 0);
  assert.equal(toPx(999, 0, 1920), 1919);
  assert.equal(toPx(500, 1920, 1920), 2880);
  assert.equal(toPx(5000, 0, 100), 99);
});

test('clickArgs and scrollArgs build xdotool argv', () => {
  assert.deepEqual(clickArgs(10, 20, 1, 2),
    ['mousemove', '10', '20', 'click', '1', 'click', '1']);
  assert.deepEqual(scrollArgs(5, 6, 'down', 500),
    ['mousemove', '5', '6', 'click', '--repeat', '13', '--delay', '10', '5']);
  assert.equal(scrollArgs(0, 0, 'up', 40)[8], '4');
});

test('glideArgs steps then click on arrival, no trailing sleep', () => {
  const steps = [{x:100,y:50,atMs:8},{x:400,y:50,atMs:16},{x:500,y:50,atMs:24}];
  assert.deepEqual(clickArgs(500, 50, 1, 1, steps),
    ['mousemove','100','50','sleep','0.008','mousemove','400','50',
     'sleep','0.008','mousemove','500','50','click','1']);
  assert.deepEqual(glideArgs(5, 6), ['mousemove','5','6']); // teleport fallback
  assert.deepEqual(ydClickSeq(500, 50, 1, 1, steps),
    [['mousemove','-a','100','50'],['mousemove','-a','400','50'],
     ['mousemove','-a','500','50'],['click','-r','1','0xC0']]);
});

test('regions tiles quadrants and halves', () => {
  const wa = { x: 0, y: 0, width: 1920, height: 1080 };
  assert.deepEqual(regions('quadrants', wa)[3], [960, 540, 960, 540]);
  assert.deepEqual(regions('halves', wa)[1], [960, 0, 960, 1080]);
  assert.equal(regions('nope', wa), null);
});

test('parseLocalReply extracts tool JSON from prose', () => {
  const r = parseLocalReply('Sure! ```json\n{"say":"Opening","tools":[{"name":"navigate","args":{"url":"youtube.com"}}],"done":false}\n```');
  assert.equal(r.say, 'Opening');
  assert.equal(r.tools[0].name, 'navigate');
  assert.equal(r.done, false);
  assert.equal(parseLocalReply('no json here'), null);
  assert.deepEqual(parseLocalReply('{"done":true}').tools, []);
});

test('atspiControls normalizes px to 0-999, drops off-display/dupes', () => {
  const bounds = { x: 1920, y: 0, width: 1920, height: 1080 };
  const out = atspiControls([
    { label: 'Save', role: 'push button', x: 2880, y: 540 },
    { label: 'Save', role: 'push button', x: 2880, y: 540 },
    { label: 'Other monitor', role: 'push button', x: 100, y: 100 },
    { label: '', role: 'entry', x: 2000, y: 100 },
    { label: 'Broken', role: 'entry', x: NaN, y: 100 },
    null,
  ], bounds);
  assert.deepEqual(out, [{ label: 'Save', role: 'push button', x: 500, y: 500 }]);
  assert.deepEqual(atspiControls([{label:'Edge',role:'push button',x:3839,y:1079}], bounds),
    [{ label: 'Edge', role: 'push button', x: 999, y: 999 }]);
  assert.deepEqual(atspiControls([{label:'Off',role:'push button',x:3840,y:10}], bounds), []);
  assert.deepEqual(atspiControls(null, bounds), []);
  assert.deepEqual(atspiControls('junk', bounds), []);
});

test('ydotool argv matches ydotool(1) syntax', () => {
  assert.deepEqual(ydClickSeq(960, 540, 1, 1),
    [['mousemove', '-a', '960', '540'], ['click', '-r', '1', '0xC0']]);
  assert.equal(ydClickSeq(0, 0, 3, 2)[1][3], '0xC1'); // right
  assert.equal(ydClickSeq(0, 0, 2, 1)[1][3], '0xC2'); // middle
  assert.deepEqual(ydKeyArgs('ctrl+shift+t'),
    ['key', '29:1', '42:1', '20:1', '20:0', '42:0', '29:0']);
  assert.deepEqual(ydKeyArgs('enter'), ['key', '28:1', '28:0']);
  assert.deepEqual(ydKeyArgs('f11'), ['key', '87:1', '87:0']);
  assert.equal(ydKeyArgs('banana'), null);
  assert.deepEqual(ydHoldArgs('shift', true), ['key', '42:1']);
  assert.deepEqual(ydHoldArgs('ctrl+shift', false), ['key', '42:0', '29:0']);
  assert.equal(ydHoldArgs('banana', true), null);
  assert.equal(keyCombo('volume_up'), 'XF86AudioRaiseVolume');
  assert.equal(ydScrollSeq('down', 500).length, 1);
  assert.equal(ydScrollSeq('down', 1500).length, 3);
  assert.equal(ydScrollSeq('sideways', 500), null);
});

test('isWayland detects session types', () => {
  assert.equal(isWayland({ XDG_SESSION_TYPE: 'wayland' }), true);
  assert.equal(isWayland({ WAYLAND_DISPLAY: 'wayland-1' }), true);
  assert.equal(isWayland({ XDG_SESSION_TYPE: 'x11' }), false);
  assert.equal(isWayland({}), false);
  assert.equal(isWayland(null), false);
});

test('punctuation keys, plus key, dangling plus, odd tiling', () => {
  assert.equal(keyCombo('ctrl+minus'), 'ctrl+minus');
  assert.equal(keyCombo('ctrl+-'), 'ctrl+minus');
  assert.equal(keyCombo('ctrl++'), 'ctrl+plus');
  assert.equal(keyCombo('ctrl+'), null);
  assert.equal(keyCombo('ctrl+;'), 'ctrl+semicolon');
  assert.deepEqual(ydKeyArgs('ctrl++'), ['key', '29:1', '42:1', '13:1', '13:0', '42:0', '29:0']); // plus needs shift, else ctrl+=
  assert.equal(ydKeyArgs('ctrl+'), null);
  const q = regions('quadrants', { x: 0, y: 0, width: 1365, height: 767 });
  assert.equal(q[0][2] + q[1][2], 1365);
  assert.equal(q[0][3] + q[2][3], 767);
  assert.equal(parseLocalReply('use {curly} then {"say":"hi","done":true} }').say, 'hi');
});

test('isOllama parses port/path; local batch capped at 20', () => {
  assert.ok(isOllama('http://127.0.0.1:11434'));
  assert.ok(isOllama('http://host:9999/api'));
  assert.ok(!isOllama('https://example.com/11434'));
  const many = JSON.stringify({ tools: Array.from({ length: 30 },
    () => ({ name: 'click', args: [] })) });
  const r = parseLocalReply(many);
  assert.equal(r.tools.length, 20);
  assert.deepEqual(r.tools[0].args, {});
});

test('key aliases and modifier-only detection', () => {
  const { modifierOnly } = require('./tools');
  assert.equal(keyCombo('page_down'), 'Next');
  assert.equal(keyCombo('meta+l'), 'super+l');
  assert.equal(keyCombo('option+c'), 'alt+c');
  assert.equal(keyCombo('arrow_left'), 'Left');
  assert.ok(modifierOnly('ctrl+shift'));
  assert.ok(!modifierOnly('ctrl+c'));
  assert.ok(!modifierOnly('enter'));
});

test('parseLocalReply done:"false" continues, name normalised', () => {
  const r = parseLocalReply(
    '{"say":" hi ","done":"false","tools":[{"name":" Click ","args":{"x":1}}]}');
  assert.equal(r.done, false);
  assert.equal(r.say, 'hi');
  assert.equal(r.tools[0].name, 'click');
});

test('parseLocalReply brace flood does not hang, prose braces skipped', () => {
  const t0 = Date.now();
  assert.equal(parseLocalReply('{'.repeat(5000) + 'x' + '}'.repeat(5000)), null);
  assert.ok(Date.now() - t0 < 2000, 'balanced scan, not quadratic pairs');
  const r = parseLocalReply('note {see docs} {"say":"a } b","done":true} tail {x}');
  assert.equal(r.say, 'a } b');
  assert.equal(r.done, true);
});

test('atspiControls zero bounds yields no NaN control; ydRepeatArgs one argv', () => {
  assert.deepEqual(atspiControls([{ label: 'A', x: 0, y: 0 }],
    { x: 0, y: 0, width: 0, height: 0 }), []);
  const { ydRepeatArgs } = require('./tools');
  assert.equal(ydRepeatArgs('backspace', 3).length, 1 + 3 * 2);
  assert.equal(ydRepeatArgs('banana', 3), null);
  assert.deepEqual(clickArgs(1, 2, 1, NaN), ['mousemove', '1', '2', 'click', '1']);
});

test('ydotool rejects a+b and duplicate modifiers like xdotool', () => {
  assert.equal(ydKeyArgs('a+b'), null);
  assert.equal(ydKeyArgs('ctrl+ctrl+c'), null);
  assert.deepEqual(ydKeyArgs('ctrl+c'), ['key', '29:1', '46:1', '46:0', '29:0']);
});

test('shifted symbols are shift+base, never a silent modifier-only press', () => {
  // xdotool key 'ctrl+!' ignores the '!' and presses ctrl alone (exit 0).
  assert.equal(keyCombo('ctrl+!'), 'ctrl+shift+1');
  assert.equal(keyCombo('ctrl+shift+!'), 'ctrl+shift+1');
  assert.equal(keyCombo('ctrl+:'), 'ctrl+shift+semicolon');
  assert.equal(keyCombo('ctrl+?'), 'ctrl+shift+slash');
  assert.deepEqual(ydKeyArgs('ctrl+!'),
    ['key', '29:1', '42:1', '2:1', '2:0', '42:0', '29:0']);
  // ydotool plus==equal code: ctrl++ must press shift too, not ctrl+=.
  assert.deepEqual(ydKeyArgs('ctrl++'),
    ['key', '29:1', '42:1', '13:1', '13:0', '42:0', '29:0']);
});

test('key names with spaces/hyphens and ctrl++ are not modifier-only', () => {
  const { modifierOnly, ydHoldArgs, regions } = require('./tools');
  assert.equal(keyCombo('page down'), 'Next');
  assert.equal(keyCombo('page-down'), 'Next');
  assert.equal(keyCombo('arrow left'), 'Left');
  assert.equal(keyCombo('ctrl+alt+del'), 'ctrl+alt+Delete');
  assert.equal(keyCombo('pgdn'), 'Next');
  assert.equal(keyCombo('space bar'), 'space');
  assert.equal(keyCombo('forward delete'), 'Delete');
  assert.equal(keyCombo('caps lock'), 'Caps_Lock');
  assert.equal(keyCombo('ctrl+-'), 'ctrl+minus'); // lone - is minus, not a separator
  assert.ok(!modifierOnly('ctrl++')); // zoom in was refused as modifiers alone
  assert.ok(modifierOnly('ctrl+shift'));
  assert.deepEqual(ydKeyArgs('page down'), ['key', '109:1', '109:0']);
  assert.deepEqual(ydHoldArgs('+', true), ['key', '42:1', '13:1']);
  assert.equal(regions('quarters', { x: 0, y: 0, width: 100, height: 80 }).length, 4);
  assert.deepEqual(regions('top left', { x: 0, y: 0, width: 100, height: 80 }),
    [[0, 0, 50, 40]]);
});

test('printscreen/numlock/menu/F13+ keys exist on xdotool and ydotool', () => {
  assert.equal(keyCombo('printscreen'), 'Print');
  assert.equal(keyCombo('print screen'), 'Print');
  assert.equal(keyCombo('ctrl+numlock'), 'ctrl+Num_Lock');
  assert.equal(keyCombo('scroll lock'), 'Scroll_Lock');
  assert.equal(keyCombo('pause'), 'Pause');
  assert.equal(keyCombo('menu'), 'Menu');
  assert.equal(keyCombo('f13'), 'F13');
  assert.equal(keyCombo('ctrl+f24'), 'ctrl+F24');
  assert.deepEqual(ydKeyArgs('printscreen'), ['key', '99:1', '99:0']);
  assert.deepEqual(ydKeyArgs('f13'), ['key', '183:1', '183:0']);
  assert.deepEqual(ydKeyArgs('menu'), ['key', '139:1', '139:0']);
});

test('numpad, break and media-alias keys on xdotool and ydotool', () => {
  assert.equal(keyCombo('numpad1'), 'KP_1');
  assert.equal(keyCombo('ctrl+numpad_plus'), 'ctrl+KP_Add');
  assert.equal(keyCombo('kp_0'), 'KP_0');
  assert.equal(keyCombo('break'), 'Pause');
  assert.equal(keyCombo('volumeup'), 'XF86AudioRaiseVolume');
  assert.equal(keyCombo('play'), 'XF86AudioPlay');
  assert.deepEqual(ydKeyArgs('numpad1'), ['key', '79:1', '79:0']);
  assert.deepEqual(ydKeyArgs('numpad_enter'), ['key', '96:1', '96:0']);
  assert.deepEqual(ydKeyArgs('play'), ['key', '164:1', '164:0']);
  assert.deepEqual(regions('topleft', { x: 0, y: 0, width: 100, height: 80 }),
    [[0, 0, 50, 40]]);
});

test('symbol key names and thirds', () => {
  assert.equal(keyCombo('ctrl+underscore'), 'ctrl+shift+minus');
  assert.equal(keyCombo('ctrl+tilde'), 'ctrl+shift+grave');
  assert.equal(keyCombo('ctrl+pipe'), 'ctrl+shift+backslash');
  assert.equal(keyCombo('ctrl+double quote'), 'ctrl+shift+apostrophe');
  assert.deepEqual(ydKeyArgs('ctrl+underscore'),
    ['key', '29:1', '42:1', '12:1', '12:0', '42:0', '29:0']);
  assert.deepEqual(regions('center_third', { x: 0, y: 0, width: 900, height: 600 }),
    [[300, 0, 300, 600]]);
});

test('kp aliases, media names, center tiling', () => {
  assert.equal(keyCombo('ctrl+kp_add'), 'ctrl+KP_Add');
  assert.equal(keyCombo('numpad_add'), 'KP_Add');
  assert.equal(keyCombo('volume_mute'), 'XF86AudioMute');
  assert.deepEqual(ydKeyArgs('kp_add'), ['key', '78:1', '78:0']);
  assert.deepEqual(regions('center', { x: 0, y: 0, width: 900, height: 600 }),
    [[225, 150, 450, 300]]);
  assert.deepEqual(regions('top_third', { x: 0, y: 0, width: 900, height: 600 }),
    [[0, 0, 900, 200]]);
});

test('media/browser keys, compass tiling', () => {
  assert.equal(keyCombo('media_stop'), 'XF86AudioStop');
  assert.equal(keyCombo('media_next'), 'XF86AudioNext');
  assert.equal(keyCombo('browser_back'), 'XF86Back');
  assert.equal(keyCombo('ctrl+backtick'), 'ctrl+grave');
  assert.deepEqual(ydKeyArgs('media_stop'), ['key', '166:1', '166:0']);
  assert.deepEqual(regions('nw', { x: 0, y: 0, width: 900, height: 600 }),
    [[0, 0, 450, 300]]);
  assert.deepEqual(regions('north', { x: 0, y: 0, width: 900, height: 600 }),
    [[0, 0, 900, 300]]);
});

test('numpad underscore, sided mods, percent tiling parity', () => {
  assert.equal(keyCombo('numpad_5'), 'KP_5');
  assert.equal(keyCombo('kp5'), 'KP_5');
  assert.equal(keyCombo('media_play_pause'), 'XF86AudioPlay');
  assert.equal(keyCombo('left_ctrl+c'), 'Control_L+c');
  assert.deepEqual(ydKeyArgs('right_alt+tab'),
    ['key', '100:1', '15:1', '15:0', '100:0']);
  const wa = { x: 0, y: 0, width: 1000, height: 600 };
  assert.deepEqual(regions('left 40%', wa), [[0, 0, 400, 600]]);
  assert.deepEqual(regions('northwest', wa), [[0, 0, 500, 300]]);
  assert.deepEqual(regions('top_two_thirds', wa), [[0, 0, 1000, 400]]);
  assert.deepEqual(regions('left 2/3', wa), [[0, 0, 666, 600]]);
});

test('altgr/sided spellings, context menu, rows tiling parity', () => {
  assert.equal(keyCombo('altgr'), 'Alt_R');
  assert.equal(keyCombo('left_option+tab'), 'Alt_L+Tab');
  assert.equal(keyCombo('left_command+space'), 'Super_L+space');
  assert.equal(keyCombo('left_win+l'), 'Super_L+l');
  assert.equal(keyCombo('context_menu'), 'Menu');
  assert.equal(keyCombo('calculator'), 'XF86Calculator');
  assert.equal(keyCombo('numpad_period'), 'KP_Decimal');
  assert.equal(keyCombo('ctrl+dot'), 'ctrl+period');
  assert.deepEqual(ydKeyArgs('altgr+e'),
    ['key', '100:1', '18:1', '18:0', '100:0']);
  const wa = { x: 0, y: 0, width: 1000, height: 800 };
  assert.deepEqual(regions('left half of screen', wa), [[0, 0, 500, 800]]);
  assert.deepEqual(regions('rows', wa),
    [[0, 0, 1000, 400], [0, 400, 1000, 400]]);
  assert.deepEqual(regions('top middle', wa), [[250, 0, 500, 400]]);
  assert.deepEqual(regions('side by side', wa),
    [[0, 0, 500, 800], [500, 0, 500, 800]]);
});

test('xf86 system keys, pip and fraction-first tiling', () => {
  assert.equal(keyCombo('zoom_in'), 'XF86ZoomIn');
  assert.equal(keyCombo('search'), 'XF86Search');
  assert.equal(keyCombo('wifi'), 'XF86WLAN');
  assert.equal(keyCombo('lock'), 'XF86ScreenSaver');
  assert.equal(keyCombo('help'), 'Help');
  assert.equal(keyCombo('fullscreen'), 'XF86FullScreen');
  assert.deepEqual(ydKeyArgs('zoom_in'), ['key', '418:1', '418:0']);
  assert.deepEqual(ydKeyArgs('wifi'), ['key', '238:1', '238:0']);
  const wa = { x: 0, y: 0, width: 1920, height: 1080 };
  assert.deepEqual(regions('pip', wa), [[1440, 810, 480, 270]]);
  assert.deepEqual(regions('3/4 left', wa), [[0, 0, 1440, 1080]]);
  assert.deepEqual(regions('leftmost third', wa), [[0, 0, 640, 1080]]);
  assert.deepEqual(regions('main left', wa), [[0, 0, 1280, 1080]]);
});
