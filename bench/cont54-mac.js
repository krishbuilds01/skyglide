// Cont54 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Jija youtube kholo", bare "enter daba do",
// "har jumma subah 9" and "roz bhorbela" all missed:
// each cost a model round trip or worse.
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
const STRIP = ['jija ', 'bahu ', 'guru ', 'kakaji '];
const COMMANDS = { 'scroll down': 'down',
  'enter daba do': 'enter', 'up daba do': 'up',
  'f5 daba do': 'f5', 'esc press kar do': 'esc' };
const SITES = { youtube: 'https://www.youtube.com',
  redis: 'https://redis.io',
  kafka: 'https://kafka.apache.org' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' kakaji', ' dadiji', ' jija'])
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
assert.deepStrictEqual(intent('jija youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('guru youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down kakaji'), 'down');
assert.strictEqual(intent('scroll down dadiji'), 'down');
assert.strictEqual(intent('enter daba do'), 'enter');
assert.strictEqual(intent('f5 daba do'), 'f5');
assert.deepStrictEqual(intent('open redis'),
  ['browser_open', 'https://redis.io']);
const GREET = new Set(['hey', 'jija', 'bahu', 'guru']);
const LIKE = new Set(['skyglide', 'skyglad', 'skyglaiid']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glad', 'glaiid'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('jija skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('guru skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glad open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glad is on'), null);
const DAY = { jumma: 'friday', aetwaar: 'sunday',
  shukrvaar: 'friday' };
const MONTH = { febvari: 'february', aktubar: 'october' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'bhorbela' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'nishi' || p[i] === 'raat')
      out.push('night');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har jumma subah 9'),
  ['weekly', 'friday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz bhorbela 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz nishi 10'),
  ['daily', 'night', '10']);
assert.deepStrictEqual(schedule('25 febvari subah 9'),
  ['25', 'february', 'morning', '9']);
row('jija-open', () => intent('open youtube'),
  () => intent('jija youtube kholo'), 20000);
row('daba-do', () => intent('scroll down'),
  () => intent('enter daba do'), 20000);
row('jumma', () => schedule('roz subah 9'),
  () => schedule('har jumma subah 9'), 20000);
console.log('cont54 ok');
