// Cont39 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Chalo/acha prefix, bro tail, kar-do on karo commands, dhundo search
// and din-mein-ek-baar schedules were all missed: each miss cost a
// model round trip (or the wake call).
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
  'acha ', 'chalo ', 'okay ', 'yaar '];
const TAIL = [' na', ' yaar', ' bhai', ' bro', ' abhi', ' jaldi'];
const SITES = { youtube: 'https://www.youtube.com',
  netflix: 'https://www.netflix.com', yt: 'https://www.youtube.com' };
const COMMANDS = { 'gaana aage karo': 'next_track',
  'tab change karo': 'ctrl+tab', 'pause karo': 'play_pause',
  'gaana lagao': 'play_pause' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of TAIL) if (s.endsWith(t)) {
      s = s.slice(0, -t.length); again = true; } }
  if (COMMANDS[s]) return COMMANDS[s];
  // Kar-do on a karo command is the same command.
  if (s.endsWith(' kar do')) {
    const base = s.slice(0, -7);
    if (COMMANDS[base] || COMMANDS[base + ' karo'])
      return COMMANDS[base] || COMMANDS[base + ' karo'];
  }
  for (const suf of [' kholo', ' chalao', ' lagao'])
    if (s.endsWith(suf)) {
      const t = s.slice(0, -suf.length);
      return SITES[t] ? ['browser_open', SITES[t]] : null;
    }
  if (s.endsWith(' dhundo'))
    return ['search', s.slice(0, -7)];
  if (s.startsWith('dhundo ')) return ['search', s.slice(7)];
  if (s.startsWith('open ')) {
    const t = s.slice(5);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  return null;
}
assert.deepStrictEqual(intent('chalo youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('open yt abhi'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('gaana aage kar do'), 'next_track');
assert.strictEqual(intent('tab change kar do'), 'ctrl+tab');
assert.deepStrictEqual(intent('netflix chalao'),
  ['browser_open', 'https://www.netflix.com']);
assert.deepStrictEqual(intent('cats dhundo'), ['search', 'cats']);
assert.strictEqual(intent('window band kar do'), null);
const GREET = new Set(['hey', 'acha', 'dekho', 'yaar', 'chalo']);
const LIKE = new Set(['skyglide', 'skyglite', 'skylite', 'skyglyd']);
function wake(text) {
  const w = text.split(' ');
  const joined = [];
  for (let i = 0; i < w.length; i++) {
    if (w[i] === 'sky' && ['glide', 'glyd', 'lite'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1])) return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('yaar skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky lite open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky lite is on'), null);
const ORD = { chauthe: '4', aathve: '8', doosre: '2' };
function schedule(text) {
  const p = text.split(' ');
  if (p[0] === 'har' && ORD[p[1]]
      && ['din', 'mahine'].includes(p[2]))
    return ['every', ORD[p[1]],
      p[2] === 'din' ? 'days' : 'months', ...p.slice(3)];
  if (p[1] === 'mein' && p[2] === 'ek' && p[3] === 'baar') {
    if (p[0] === 'din') return ['daily', ...p.slice(4)];
    if (p[0] === 'ghante') return ['every', 'hour', ...p.slice(4)];
    if (p[0] === 'minute') return ['every', 'minute', ...p.slice(4)];
  }
  if (p.includes('pehli') && p.includes('tareekh'))
    return ['monthly', '1st', ...p.slice(p.indexOf('tareekh') + 1)];
  return null;
}
assert.deepStrictEqual(schedule('din mein ek baar subah 9'),
  ['daily', 'subah', '9']);
assert.deepStrictEqual(schedule('ghante mein ek baar'),
  ['every', 'hour']);
assert.deepStrictEqual(schedule('har chauthe din subah 9'),
  ['every', '4', 'days', 'subah', '9']);
assert.deepStrictEqual(
  schedule('har mahine ki pehli tareekh subah 9'),
  ['monthly', '1st', 'subah', '9']);
row('chalo-open', () => intent('open youtube'),
  () => intent('chalo youtube kholo'), 20000);
row('kar-do', () => intent('gaana aage karo'),
  () => intent('gaana aage kar do'), 20000);
row('wake-yaar', () => wake('hey skyglide open chrome'),
  () => wake('yaar skyglide open chrome'), 20000);
console.log('cont39 ok');
