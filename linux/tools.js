// Pure xdotool command generation for Skyglide Linux, kept separate so it
// can be unit-tested without Electron or an X server. Input is X11-first:
// xdotool cannot drive native Wayland windows (use an X11 session, or
// ydotool with its daemon — see README).
const KEY = { enter: 'Return', return: 'Return', tab: 'Tab', escape: 'Escape', esc: 'Escape',
  backspace: 'BackSpace', delete: 'Delete', space: 'space', up: 'Up', down: 'Down',
  left: 'Left', right: 'Right', home: 'Home', end: 'End', pageup: 'Prior', pagedown: 'Next',
  insert: 'Insert', ctrl: 'ctrl', control: 'ctrl', alt: 'alt', shift: 'shift',
  win: 'super', cmd: 'super', super: 'super' };
for (let i = 1; i <= 12; i++) KEY['f' + i] = 'F' + i;

// "ctrl+shift+t" -> "ctrl+shift+t" (xdotool key syntax), null if unknown.
function keyCombo(keys) {
  const names = String(keys || '').toLowerCase().split('+').map((k) => k.trim()).filter(Boolean);
  if (!names.length) return null;
  const mapped = names.map((k) => KEY[k] || (k.length === 1 ? k : null));
  return mapped.includes(null) ? null : mapped.join('+');
}

// Model coordinates are 0-999 across the display; xdotool wants pixels.
function toPx(v, offset, size) {
  return offset + Math.round(Math.min(999, Math.max(0, v || 0)) / 999 * (size - 1));
}

// xdotool argv for a click at pixel x,y. Buttons: 1 left, 2 middle, 3 right,
// 4/5 wheel up/down, 6/7 wheel left/right.
function clickArgs(x, y, button, clicks) {
  const args = ['mousemove', String(x), String(y)];
  for (let i = 0; i < clicks; i++) args.push('click', String(button));
  return args;
}

function scrollArgs(x, y, direction, amount) {
  const btn = { up: 4, down: 5, left: 6, right: 7 }[direction] || 5;
  // amount is points (~500 = half a screen); one wheel notch is ~40 points.
  const notches = Math.max(1, Math.min(50, Math.round((amount || 500) / 40)));
  return ['mousemove', String(x), String(y), 'click', '--repeat', String(notches), '--delay', '10', String(btn)];
}

// Tile regions for a work area, same layouts as Mac/Windows.
function regions(layout, wa) {
  const hw = Math.floor(wa.width / 2), hh = Math.floor(wa.height / 2);
  const tl = [wa.x, wa.y, hw, hh], tr = [wa.x + hw, wa.y, hw, hh];
  const bl = [wa.x, wa.y + hh, hw, hh], br = [wa.x + hw, wa.y + hh, hw, hh];
  return {
    quadrants: [tl, tr, bl, br], halves: [[wa.x, wa.y, hw, wa.height], [wa.x + hw, wa.y, hw, wa.height]],
    left: [[wa.x, wa.y, hw, wa.height]], right: [[wa.x + hw, wa.y, hw, wa.height]],
    top: [[wa.x, wa.y, wa.width, hh]], bottom: [[wa.x, wa.y + hh, wa.width, hh]],
    top_left: [tl], top_right: [tr], bottom_left: [bl], bottom_right: [br],
    full: [[wa.x, wa.y, wa.width, wa.height]],
  }[layout] || null;
}

// Parse one local-model reply into {say, tools, done}. Models wrap JSON in
// prose or code fences; take the outermost {...} and validate tool shapes.
function parseLocalReply(text) {
  const start = String(text || '').indexOf('{'), end = String(text || '').lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  let j; try { j = JSON.parse(String(text).slice(start, end + 1)); } catch { return null; }
  const tools = Array.isArray(j.tools) ? j.tools
    .filter((t) => t && typeof t.name === 'string')
    .map((t) => ({ name: t.name, args: (t.args && typeof t.args === 'object') ? t.args : {} })) : [];
  return { say: typeof j.say === 'string' ? j.say : '', tools, done: !!j.done };
}

module.exports = { KEY, keyCombo, toPx, clickArgs, scrollArgs, regions, parseLocalReply };
