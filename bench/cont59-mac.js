// Cont59 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Parnaana youtube kholo", bare "pageup dabaa dijiye",
// "har somavaar subah 9" and "roz dhuhr" all missed.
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
const STRIP = ['parnaana ', 'nanadji ', 'aacharya ', 'paadri '];
const COMMANDS = { 'scroll down': 'down',
  'pageup dabaa dijiye': 'pageup',
  'pagedown dabaa dijiye': 'pagedown',
  'insert dabaa dena': 'insert' };
const SITES = { youtube: 'https://www.youtube.com',
  instantdb: 'https://www.instantdb.com' };
const PHRASES = { 'instant db':
    'https://www.instantdb.com',
  'read ai': 'https://www.read.ai' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' saasji', ' paadri', ' parnaana'])
      if (s.endsWith(t)) { s = s.slice(0, -t.length); again = true; } }
  if (COMMANDS[s]) return COMMANDS[s];
  if (s.startsWith('open ')) {
    const t = s.slice(5);
    const url = PHRASES[t] || SITES[t];
    return url ? ['browser_open', url] : null;
  }
  if (s.endsWith(' kholo')) {
    const t = s.slice(0, -6);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  return null;
}
assert.deepStrictEqual(intent('parnaana youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('aacharya youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down saasji'), 'down');
assert.strictEqual(intent('scroll down paadri'), 'down');
assert.strictEqual(intent('pageup dabaa dijiye'), 'pageup');
assert.strictEqual(intent('pagedown dabaa dijiye'), 'pagedown');
assert.deepStrictEqual(intent('open instantdb'),
  ['browser_open', 'https://www.instantdb.com']);
assert.deepStrictEqual(intent('open read ai'),
  ['browser_open', 'https://www.read.ai']);
const GREET = new Set(['hey', 'parnaana', 'nanadji']);
const LIKE = new Set(['skyglide', 'skygladdiii']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladdiii', 'glaadiii'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('parnaana skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('nanadji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdiii open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdiii is on'), null);
const DAY = { somavaar: 'monday', mangalavaar: 'tuesday' };
const MONTH = { maarchi: 'march' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'tahajjud' || p[i] === 'subah')
      out.push(p[i] === 'tahajjud' ? 'night' : 'morning');
    else if (p[i] === 'dhuhr' || p[i] === 'dopahar')
      out.push('afternoon');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har somavaar subah 9'),
  ['weekly', 'monday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz tahajjud 4'),
  ['daily', 'night', '4']);
assert.deepStrictEqual(schedule('roz dhuhr 1'),
  ['daily', 'afternoon', '1']);
assert.deepStrictEqual(schedule('9 maarchi subah 9'),
  ['9', 'march', 'morning', '9']);
row('parnaana-open', () => intent('open youtube'),
  () => intent('parnaana youtube kholo'), 20000);
row('dabaa-dijiye', () => intent('scroll down'),
  () => intent('pageup dabaa dijiye'), 20000);
row('somavaar', () => schedule('roz subah 9'),
  () => schedule('har somavaar subah 9'), 20000);
console.log('cont59 ok');
