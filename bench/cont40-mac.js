// Cont40 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Sun/arey prefix, scroll-neeche-karo, gaana-aage bare, dhundo with
// the site named, and the saade-nau clock were all missed: each miss
// cost a model round trip (or the wake call).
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
const STRIP = ['hey skyglide ', 'please ', 'zara ', 'dekho ',
  'acha ', 'chalo ', 'yaar ', 'sun ', 'arey ', 'dekh ', 'kripya '];
const TAIL = [' na', ' yaar', ' bhai', ' bro', ' zara', ' naa'];
const SITES = { youtube: 'https://www.youtube.com',
  onecompiler: 'https://onecompiler.com' };
const COMMANDS = { 'scroll neeche karo': 'down',
  'gaana aage': 'next_track', 'tab aage': 'ctrl+tab',
  'dusra gaana chalao': 'next_track', 'sound band karo': 'mute' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of TAIL) if (s.endsWith(t)) {
      s = s.slice(0, -t.length); again = true; } }
  if (COMMANDS[s]) return COMMANDS[s];
  for (const suf of [' kholo', ' chalao'])
    if (s.endsWith(suf)) {
      const t = s.slice(0, -suf.length);
      return SITES[t] ? ['browser_open', SITES[t]] : null;
    }
  if (s.startsWith('youtube pe ')) {
    let q = s.slice(11);
    for (const p of ['dhundo ', 'dhoondo ', 'search '])
      if (q.startsWith(p)) q = q.slice(p.length);
    return ['search', 'youtube', q];
  }
  if (s.endsWith(' dhundo')) {
    let q = s.slice(0, -7), where = 'google';
    for (const [tail, named] of [[' youtube pe', 'youtube'],
        [' google pe', 'google']])
      if (q.endsWith(tail)) { q = q.slice(0, -tail.length); where = named; }
    return ['search', where, q];
  }
  if (s.startsWith('open ')) {
    const t = s.slice(5);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  return null;
}
assert.deepStrictEqual(intent('sun youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('kripya scroll neeche karo'), 'down');
assert.strictEqual(intent('gaana aage'), 'next_track');
assert.deepStrictEqual(intent('cats youtube pe dhundo'),
  ['search', 'youtube', 'cats']);
assert.deepStrictEqual(intent('youtube pe dhundo cats'),
  ['search', 'youtube', 'cats']);
assert.strictEqual(intent('window band karo'), null);
const GREET = new Set(['hey', 'acha', 'dekho', 'yaar', 'dekh', 'oi']);
const LIKE = new Set(['skyglide', 'skyglite', 'skiglyd', 'skyglayd']);
function wake(text) {
  const w = text.split(' ');
  const joined = [];
  for (let i = 0; i < w.length; i++) {
    if (w[i] === 'sky' && ['glide', 'lite', 'glite'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1])) return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('dekh skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glite open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glite is on'), null);
const NUM = { ek: 1, chhe: 6, nau: 9, das: 10 };
const ORD = { gyarahve: '11' };
function schedule(text) {
  const p = text.split(' ');
  const i = p.findIndex((x) => ['saade', 'sava', 'paune'].includes(x));
  if (i >= 0 && NUM[p[i + 1]] && p[i + 2] === 'baje') {
    const n = NUM[p[i + 1]];
    const hour = p[i] === 'paune' ? (n === 1 ? 12 : n - 1) : n;
    const minute = p[i] === 'saade' ? '30' : p[i] === 'sava' ? '15' : '45';
    return [...p.slice(0, i), `${hour}:${minute}`];
  }
  if (p[0] === 'har' && ORD[p[1]] && p[2] === 'din')
    return ['every', ORD[p[1]], 'days', ...p.slice(3)];
  if (p[0] === 'narso') return ['in', '3d', ...p.slice(1)];
  if (p.includes('chhathi') && p.includes('tareekh'))
    return ['monthly', '6th', ...p.slice(p.indexOf('tareekh') + 1)];
  return null;
}
assert.deepStrictEqual(schedule('roz subah saade nau baje'),
  ['roz', 'subah', '9:30']);
assert.deepStrictEqual(schedule('roz paune das baje'),
  ['roz', '9:45']);
assert.deepStrictEqual(schedule('har gyarahve din subah 9'),
  ['every', '11', 'days', 'subah', '9']);
assert.deepStrictEqual(
  schedule('har mahine ki chhathi tareekh subah 9'),
  ['monthly', '6th', 'subah', '9']);
row('sun-open', () => intent('open youtube'),
  () => intent('sun youtube kholo'), 20000);
row('gaana-aage', () => intent('dusra gaana chalao'),
  () => intent('gaana aage'), 20000);
row('saade-clock', () => schedule('roz subah 9 baje'),
  () => schedule('roz subah saade nau baje'), 20000);
console.log('cont40 ok');
