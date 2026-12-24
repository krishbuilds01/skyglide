// Cont42 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Cats khojo", "sir youtube kholo", "roshni badhao", "good night
// skyglide", "mahine ke pehle somvaar" and "kal subah saade nau"
// (no baje) all missed: each cost a model round trip or the call.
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
const STRIP = ['hey skyglide ', 'please ', 'zara ', 'sun ',
  'namaste ', 'sir ', 'boss ', 'madam '];
const COMMANDS = { 'scroll down': 'down', 'another tab': 'cmd+t',
  'roshni badhao': 'brightness_up', 'make it louder': 'volume_up' };
const SITES = { youtube: 'https://www.youtube.com',
  deepseek: 'https://chat.deepseek.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' sir', ' boss', ' madam'])
      if (s.endsWith(t)) { s = s.slice(0, -t.length); again = true; } }
  if (COMMANDS[s]) return COMMANDS[s];
  for (const suf of [' khojo', ' search kar', ' dhund'])
    if (s.endsWith(suf))
      return ['search', 'google', s.slice(0, -suf.length)];
  for (const pre of ['khojo ', 'search kar ', 'dhund '])
    if (s.startsWith(pre))
      return ['search', 'google', s.slice(pre.length)];
  if (s.endsWith(' open kar'))
    s = 'open ' + s.slice(0, -9);
  if (s.startsWith('open kar '))
    s = 'open ' + s.slice(9);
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
assert.deepStrictEqual(intent('cats khojo'),
  ['search', 'google', 'cats']);
assert.deepStrictEqual(intent('khojo cats'),
  ['search', 'google', 'cats']);
assert.deepStrictEqual(intent('sir youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down boss'), 'down');
assert.strictEqual(intent('roshni badhao'), 'brightness_up');
assert.deepStrictEqual(intent('youtube open kar'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('open deepseek'),
  ['browser_open', 'https://chat.deepseek.com']);
const GREET = new Set(['hey', 'good', 'shubh', 'sir', 'boss']);
const FILL = new Set(['night', 'ratri', 'sahab', 'ji']);
const LIKE = new Set(['skyglide', 'skyglaid']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glade', 'gliding'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]) ||
      (i > 1 && FILL.has(joined[i - 1]) &&
       GREET.has(joined[i - 2])))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('good night skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('shubh ratri skyglide'), []);
assert.deepStrictEqual(wake('sir sky glade open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glade is on'), null);
const NUM = { iksath: '61', nau: '9', das: '10' };
const NTH = { pehle: 'first', aakhri: 'last' };
const DAYS = new Set(['somvaar', 'shukravaar', 'budhvaar']);
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (['saade', 'sava', 'paune'].includes(p[i]) &&
        NUM[p[i + 1]] && i + 2 === p.length) {
      const n = Number(NUM[p[i + 1]]);
      const hour = p[i] === 'paune' ? n - 1 : n;
      const min = p[i] === 'saade' ? '30'
        : p[i] === 'sava' ? '15' : '45';
      out.push(`${hour}:${min}`); i++;
    } else if (NTH[p[i]] && DAYS.has(p[i + 1])) {
      out.push(NTH[p[i]]);
    } else if (p[i] === 'se' && DAYS.has(out[out.length - 1]) &&
               DAYS.has(p[i + 1])) {
      out.push('to');
    } else if (p[i] === 'aur' || p[i] === 'weekly') {
      // grammar, dropped in the days set
    } else out.push(NUM[p[i]] || p[i]);
  }
  return out;
}
assert.deepStrictEqual(schedule('kal subah saade nau'),
  ['kal', 'subah', '9:30']);
assert.deepStrictEqual(
  schedule('mahine ke pehle somvaar subah 9'),
  ['mahine', 'ke', 'first', 'somvaar', 'subah', '9']);
assert.deepStrictEqual(schedule('somvaar se shukravaar subah 9'),
  ['somvaar', 'to', 'shukravaar', 'subah', '9']);
assert.deepStrictEqual(schedule('iksath minute baad'),
  ['61', 'minute', 'baad']);
row('khojo', () => intent('search cats'),
  () => intent('cats khojo'), 20000);
row('sir-open', () => intent('open youtube'),
  () => intent('sir youtube kholo'), 20000);
row('saade-nau', () => schedule('kal subah 9 baje'),
  () => schedule('kal subah saade nau'), 20000);
console.log('cont42 ok');
