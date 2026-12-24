// Cont58 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Khalaaji youtube kholo", bare "pageup dabaa do",
// "har adityavaara subah 9" and "roz iftar" all missed.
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
const STRIP = ['khalaaji ', 'chaacha ', 'ustaad ', 'yaarji '];
const COMMANDS = { 'scroll down': 'down',
  'pageup dabaa do': 'pageup',
  'pagedown dabaa do': 'pagedown',
  'pageup dabao': 'pageup' };
const SITES = { youtube: 'https://www.youtube.com',
  auth0: 'https://auth0.com' };
const PHRASES = { 'super tokens':
    'https://supertokens.com',
  'pocket base': 'https://pocketbase.io' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' chaachi', ' yaarji', ' khalaaji'])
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
assert.deepStrictEqual(intent('khalaaji youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('ustaad youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down chaachi'), 'down');
assert.strictEqual(intent('scroll down yaarji'), 'down');
assert.strictEqual(intent('pageup dabaa do'), 'pageup');
assert.strictEqual(intent('pagedown dabaa do'), 'pagedown');
assert.deepStrictEqual(intent('open auth0'),
  ['browser_open', 'https://auth0.com']);
assert.deepStrictEqual(intent('open super tokens'),
  ['browser_open', 'https://supertokens.com']);
const GREET = new Set(['hey', 'khalaaji', 'chaacha']);
const LIKE = new Set(['skyglide', 'skygladdii']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladdii', 'glaadii'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('khalaaji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('chaacha skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdii open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdii is on'), null);
const DAY = { adityavaara: 'sunday', bhaumavaar: 'tuesday' };
const MONTH = { janvariii: 'january' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'taraweeh' || p[i] === 'subah')
      out.push(p[i] === 'taraweeh' ? 'night' : 'morning');
    else if (p[i] === 'iftar' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har adityavaara subah 9'),
  ['weekly', 'sunday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz taraweeh 9'),
  ['daily', 'night', '9']);
assert.deepStrictEqual(schedule('roz iftar 7'),
  ['daily', 'evening', '7']);
assert.deepStrictEqual(schedule('9 janvariii subah 9'),
  ['9', 'january', 'morning', '9']);
row('khalaaji-open', () => intent('open youtube'),
  () => intent('khalaaji youtube kholo'), 20000);
row('dabaa-do', () => intent('scroll down'),
  () => intent('pageup dabaa do'), 20000);
row('adityavaara', () => schedule('roz subah 9'),
  () => schedule('har adityavaara subah 9'), 20000);
console.log('cont58 ok');
