// Cont44 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Suno na youtube kholo" (strip left "na"), "gaana roko",
// "prati din", "ek din chhod ke" and "hafte bhar baad" all
// missed: each cost a model round trip or worse.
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
const STRIP = ['suno na ', 'dekho na ', 'suno ', 'dekho ',
  'guruji ', 'teacher ', 'yaaron ', 'doston '];
const COMMANDS = { 'scroll down': 'down',
  'gaana roko': 'play_pause',
  'pichhla tab': 'ctrl+shift+tab',
  'bookmarks kholo': 'cmd+shift+o',
  'page pe dhundo': 'cmd+f' };
const SITES = { youtube: 'https://www.youtube.com',
  gamma: 'https://gamma.app', v0: 'https://v0.app' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' guruji', ' doston'])
      if (s.endsWith(t)) { s = s.slice(0, -t.length); again = true; } }
  if (COMMANDS[s]) return COMMANDS[s];
  if (s.startsWith('open ')) {
    const t = s.slice(5);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  if (s.endsWith(' kholo')) {
    const t = s.slice(0, -6);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  return null;
}
assert.deepStrictEqual(intent('suno na youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('guruji youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down doston'), 'down');
assert.strictEqual(intent('gaana roko'), 'play_pause');
assert.strictEqual(intent('pichhla tab'), 'ctrl+shift+tab');
assert.deepStrictEqual(intent('open gamma'),
  ['browser_open', 'https://gamma.app']);
assert.deepStrictEqual(intent('open v0'),
  ['browser_open', 'https://v0.app']);
const GREET = new Set(['hey', 'guruji', 'teacher', 'yaaron',
  'doston', 'bhaiyon']);
const LIKE = new Set(['skyglide', 'skiglade', 'skiglyder',
  'skyglyding']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glyding', 'glid'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('guruji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('yaaron skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glyding open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glyding is on'), null);
const NUM = { chaalis: '40', ikkees: '21' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (p[i] === 'prati' &&
        ['din', 'hafte', 'mahine', 'ghante'].includes(p[i + 1])) {
      out.push({ din: 'daily', hafte: 'weekly',
        mahine: 'monthly', ghante: 'every hour' }[p[i + 1]]);
      i++;
    } else if (p[i] === 'ek' && p[i + 1] === 'din' &&
               p[i + 2] === 'chhod') {
      out.push('every', '2', 'days'); i += 2;
      if (p[i + 1] === 'ke') i++;
    } else if (p[i] === 'aadhi' && p[i + 1] === 'raat') {
      out.push('midnight'); i++;
    } else if (p[i] === 'bhar' &&
               ['week', 'month', 'monthly'].includes(out[out.length - 1])) {
      if (out[out.length - 1] === 'monthly')
        out[out.length - 1] = 'month';
      out.splice(out.length - 1, 0, '1');
    } else if (p[i] === 'hafte') out.push('week');
    else if (p[i] === 'mahine') out.push('monthly');
    else out.push(NUM[p[i]] || p[i]);
  }
  return out;
}
assert.deepStrictEqual(schedule('prati din subah 9'),
  ['daily', 'subah', '9']);
assert.deepStrictEqual(schedule('prati hafte somvaar subah 9'),
  ['weekly', 'somvaar', 'subah', '9']);
assert.deepStrictEqual(schedule('ek din chhod ke subah 9'),
  ['every', '2', 'days', 'subah', '9']);
assert.deepStrictEqual(schedule('roz aadhi raat'),
  ['roz', 'midnight']);
assert.deepStrictEqual(schedule('hafte bhar baad'),
  ['1', 'week', 'baad']);
assert.deepStrictEqual(schedule('mahine bhar baad'),
  ['1', 'month', 'baad']);
assert.deepStrictEqual(schedule('chaalis minute baad'),
  ['40', 'minute', 'baad']);
row('suno-na', () => intent('open youtube'),
  () => intent('suno na youtube kholo'), 20000);
row('gaana-roko', () => intent('scroll down'),
  () => intent('gaana roko'), 20000);
row('prati-din', () => schedule('roz subah 9'),
  () => schedule('prati din subah 9'), 20000);
console.log('cont44 ok');
