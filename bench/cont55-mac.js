// Cont55 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Parpoti youtube kholo", bare "f2 daba do",
// "har suryavaar subah 9" and "roz sunrise" all missed:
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
const STRIP = ['parpoti ', 'saasuma ', 'thakurda ', 'bhabhiji '];
const COMMANDS = { 'scroll down': 'down',
  'f2 daba do': 'f2', 'f11 daba do': 'f11',
  'enter dabado': 'enter', 'escape press kar do': 'escape' };
const SITES = { youtube: 'https://www.youtube.com',
  wix: 'https://www.wix.com',
  mongodb: 'https://www.mongodb.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' bhabhiji', ' derani', ' parpoti'])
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
assert.deepStrictEqual(intent('parpoti youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('thakurda youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down bhabhiji'), 'down');
assert.strictEqual(intent('scroll down derani'), 'down');
assert.strictEqual(intent('f2 daba do'), 'f2');
assert.strictEqual(intent('enter dabado'), 'enter');
assert.deepStrictEqual(intent('open wix'),
  ['browser_open', 'https://www.wix.com']);
const GREET = new Set(['hey', 'parpoti', 'saasuma']);
const LIKE = new Set(['skyglide', 'skygladde', 'skyglaiide']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladde', 'glaiide'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('parpoti skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('saasuma skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladde open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladde is on'), null);
const DAY = { suryavaar: 'sunday', bhoumavaar: 'tuesday',
  jumma: 'friday' };
const MONTH = { febwari: 'february', aktobhar: 'october' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'sunrise' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'sunset' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har suryavaar subah 9'),
  ['weekly', 'sunday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz sunrise 6'),
  ['daily', 'morning', '6']);
assert.deepStrictEqual(schedule('roz sunset 7'),
  ['daily', 'evening', '7']);
assert.deepStrictEqual(schedule('25 febwari subah 9'),
  ['25', 'february', 'morning', '9']);
row('parpoti-open', () => intent('open youtube'),
  () => intent('parpoti youtube kholo'), 20000);
row('daba-do', () => intent('scroll down'),
  () => intent('f2 daba do'), 20000);
row('suryavaar', () => schedule('roz subah 9'),
  () => schedule('har suryavaar subah 9'), 20000);
console.log('cont55 ok');
