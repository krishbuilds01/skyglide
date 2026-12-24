// Cont31 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Counted/Hinglish instant commands, aur/phir joins, tab numbers,
// symbol/spoken keys, wake fillers, Hinglish schedule times were
// all missed: each miss cost a whole model round trip (or the wake
// call entirely). Mirrors assert the new behaviour; old = nil.
const assert = require('assert');
function bench(fn, rounds) {
  const t0 = process.hrtime.bigint();
  for (let r = 0; r < rounds; r++) fn();
  return Number(process.hrtime.bigint() - t0) / 1e6 / rounds;
}
function row(name, oldFn, newFn, rounds) {
  const o = bench(oldFn, rounds), n = bench(newFn, rounds);
  console.log(`${name} [JS mirror]: ${o.toFixed(4)}ms vs ${n.toFixed(4)}ms (${(o / n).toFixed(1)}x)`);
}

// Instant counted commands mirror.
const COMMANDS = {
  'volume up': ['system_key', { key: 'volume_up' }],
  'volume badhao': ['system_key', { key: 'volume_up', times: '2' }],
  'scroll down': ['scroll', { direction: 'down' }],
  'zoom in': ['hotkey', { keys: 'cmd+=' }],
  'page down': ['press_key', { key: 'pagedown' }],
  'go back': ['go_back', {}],
};
const COUNT = { one: 1, two: 2, three: 3, four: 4, five: 5, six: 6,
  seven: 7, eight: 8, nine: 9, ten: 10, ek: 1, do: 2, teen: 3,
  chaar: 4, paanch: 5, chhe: 6, saat: 7, aath: 8, nau: 9, das: 10 };
function counted(seg) {
  let base = null, n = null;
  if (seg.endsWith(' twice')) { base = seg.slice(0, -6); n = 2; }
  else if (seg.endsWith(' thrice')) { base = seg.slice(0, -7); n = 3; }
  else {
    const w = seg.split(' ');
    const num = s => COUNT[s] ?? (/^\d+$/.test(s) ? +s : null);
    if (w.length >= 3 && ['times', 'time', 'baar'].includes(w.at(-1))) {
      n = num(w.at(-2)); base = w.slice(0, -2).join(' ');
    } else if (w.length >= 3 && ['times', 'baar'].includes(w[1])) {
      n = num(w[0]); base = w.slice(2).join(' ');
    }
  }
  if (!base || !n || n < 1 || n > 20 || !COMMANDS[base]) return null;
  const [tool, raw] = COMMANDS[base];
  if (!['system_key', 'scroll', 'hotkey', 'press_key'].includes(tool))
    return null;
  const args = { ...raw };
  if (tool === 'system_key')
    args.times = String(Math.min(16, (+(args.times ?? 1)) * n));
  else if (tool === 'scroll')
    args.amount = String(Math.min(5000, (+(args.amount ?? 500)) * n));
  else args.times = String(Math.min(10, n));
  return [tool, args];
}
assert.deepStrictEqual(counted('volume up 3 times'),
  ['system_key', { key: 'volume_up', times: '3' }]);
assert.deepStrictEqual(counted('volume badhao do baar'),
  ['system_key', { key: 'volume_up', times: '4' }]);
assert.deepStrictEqual(counted('do baar volume badhao'),
  ['system_key', { key: 'volume_up', times: '4' }]);
assert.deepStrictEqual(counted('scroll down twice'),
  ['scroll', { direction: 'down', amount: '1000' }]);
assert.deepStrictEqual(counted('zoom in thrice'),
  ['hotkey', { keys: 'cmd+=', times: '3' }]);
assert.deepStrictEqual(counted('page down 5 times'),
  ['press_key', { key: 'pagedown', times: '5' }]);
assert.strictEqual(counted('go back twice'), null); // no times arg
assert.strictEqual(counted('volume up 99 times'), null);
assert.strictEqual(counted('volume up'), null); // exact path owns it
// Counted lookup is one dict hit after the exact miss, not a regex
// scan per command: mirror the door tax on a plain segment.
row('counted miss tax', () => COMMANDS['open youtube'],
  () => counted('open youtube'), 200000);

// Hinglish joins mirror: aur/phir split like and/then.
const boundary = /\s+(?:and then|then|and|uske baad|aur|phir|fir)\s+|,\s+/;
assert.deepStrictEqual('chrome kholo aur youtube kholo'.split(boundary),
  ['chrome kholo', 'youtube kholo']);
assert.deepStrictEqual('youtube kholo phir mr beast search karo'
  .split(boundary), ['youtube kholo', 'mr beast search karo']);
assert.deepStrictEqual('open youtube and search cats'.split(boundary),
  ['open youtube', 'search cats']);

// Tab numbers mirror.
const ORD = { first: 1, second: 2, third: 3, fourth: 4, fifth: 5,
  sixth: 6, seventh: 7, eighth: 8, ninth: 9 };
function tab(seg) {
  const w = seg.split(' ');
  const num = s => ORD[s] ?? COUNT[s] ?? (/^\d+$/.test(s) ? +s : null);
  let n = null;
  if (w.length === 2 && w[0] === 'tab') n = num(w[1]);
  else if (w.length === 2 && w[1] === 'tab') n = num(w[0]);
  else if (w.at(-2) === 'tab') n = num(w.at(-1));
  return n >= 1 && n <= 9 ? 'cmd+' + n : null;
}
assert.strictEqual(tab('tab 3'), 'cmd+3');
assert.strictEqual(tab('fourth tab'), 'cmd+4');
assert.strictEqual(tab('go to tab 9'), 'cmd+9');
assert.strictEqual(tab('tab 12'), null);
assert.strictEqual(tab('close tab'), null);

// Clean mirror: danda/ellipsis/curly quotes are punctuation too.
const clean = s => s.toLowerCase().split(/\s+/).join(' ')
  .replace(/^["'“‘«]+/, '').replace(/[.!?,;:।…"”’)\]]+$/, '');
assert.strictEqual(clean('scroll down।'), 'scroll down');
assert.strictEqual(clean('“open youtube”'), 'open youtube');
assert.strictEqual(clean('volume up...'), 'volume up');

// Keys mirror: symbol combos and spoken plus.
const SYM = { '⌘': 'cmd', '⌥': 'option', '⌃': 'ctrl', '⇧': 'shift',
  '↩': 'enter', '⌫': 'backspace', '⎋': 'escape', '⇥': 'tab',
  '↑': 'up', '↓': 'down', '←': 'left', '→': 'right' };
const MODS = new Set(['cmd', 'option', 'ctrl', 'shift']);
function expandKeys(text) {
  let out = '';
  for (const ch of text) {
    if (SYM[ch]) {
      if (out && !out.endsWith('+')) out += '+';
      out += SYM[ch] + (MODS.has(SYM[ch]) ? '+' : '');
    } else if (!(ch === '+' && out.endsWith('+'))) out += ch;
  }
  return out.replace(/\+$/, '');
}
assert.strictEqual(expandKeys('⌘⇧T'), 'cmd+shift+T');
assert.strictEqual(expandKeys('⌘+t'), 'cmd+t');
assert.strictEqual(expandKeys('⌘'), 'cmd');
assert.strictEqual(expandKeys('⇧⌘↩'), 'shift+cmd+enter');
const spokenPlus = w => w.length >= 3
  ? w.filter((x, i) => !(x === 'plus' && i < w.length - 1)) : w;
assert.deepStrictEqual(spokenPlus(['cmd', 'plus', 't']), ['cmd', 't']);
assert.deepStrictEqual(spokenPlus(['command', 'plus', 'shift', 'plus', 't']),
  ['command', 'shift', 't']);
assert.deepStrictEqual(spokenPlus(['cmd', 'plus']), ['cmd', 'plus']);

// Wake fillers mirror: up to two filler words after the greeting.
const GREET = new Set(['hey', 'ok', 'okay', 'hello', 'hi']);
const FILL = new Set(['there', 'so', 'then', 'now', 'you', 'um', 'uh',
  'please']);
function wake(words) {
  const i = words.indexOf('skyglide');
  if (i < 0) return null;
  if (i === 0 || GREET.has(words[i - 1])) return words.slice(i + 1);
  if (i > 1 && FILL.has(words[i - 1]) && GREET.has(words[i - 2]))
    return words.slice(i + 1);
  if (i > 2 && FILL.has(words[i - 1]) && FILL.has(words[i - 2])
      && GREET.has(words[i - 3])) return words.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake(['hey', 'there', 'you', 'skyglide', 'open']),
  ['open']);
assert.deepStrictEqual(wake(['ok', 'so', 'then', 'skyglide']), []);
assert.deepStrictEqual(wake(['hey', 'um', 'skyglide']), []);
assert.strictEqual(wake(['hey', 'there', 'friend', 'skyglide']), null);
assert.strictEqual(wake(['the', 'skyglide', 'app']), null);

// Schedule Hinglish mirror: daypart words + baje + kal/har roz.
function hinglishSpec(parts) {
  const day = { subah: 'morning', dopahar: 'afternoon',
    shaam: 'evening', sham: 'evening', raat: 'night' };
  const out = [];
  for (let i = 0; i < parts.length; i++) {
    const p = parts[i];
    if (p === 'baje' || p === 'bajey') continue;
    if (p === 'har' && ['roz', 'din'].includes(parts[i + 1])) {
      out.push('daily'); i++; continue;
    }
    if (p === 'kal') { out.push('tomorrow'); continue; }
    if (p === 'aaj') { out.push('tonight'); continue; }
    if (p === 'roz' || p === 'rozana') { out.push('daily'); continue; }
    out.push(day[p] ?? p);
  }
  return out;
}
assert.deepStrictEqual(hinglishSpec(['kal', 'subah', '9', 'baje']),
  ['tomorrow', 'morning', '9']);
assert.deepStrictEqual(hinglishSpec(['har', 'roz', 'shaam', '6', 'baje']),
  ['daily', 'evening', '6']);
assert.deepStrictEqual(hinglishSpec(['aaj', 'raat', '9', 'baje']),
  ['tonight', 'night', '9']);
assert.deepStrictEqual(hinglishSpec(['daily', '9am']), ['daily', '9am']);

console.log('cont31 ok');
