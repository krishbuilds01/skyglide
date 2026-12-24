// Cont61 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Taaijii youtube kholo", bare "up dabaa dijiye",
// "har sombaara subah 9" and "roz fajar" all missed.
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
const STRIP = ['jeejui ', 'jeeju ', 'daadii ', 'potaa '];
const COMMANDS = { 'scroll down': 'down',
  'up dabaa dijiye': 'home',
  'enter dabaa dijiye': 'end',
  'tab dabaa dena': 'delete' };
const SITES = { youtube: 'https://www.youtube.com',
  zendesk: 'https://zendesk.com' };
const PHRASES = { 'fresh desk':
    'https://www.freshworks.com/freshdesk',
  'smart sheet': 'https://www.smartsheet.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' bhatijaa', ' potaa', ' jeejui'])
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
assert.deepStrictEqual(intent('jeejui youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('daadii youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down bhatijaa'), 'down');
assert.strictEqual(intent('scroll down potaa'), 'down');
assert.strictEqual(intent('up dabaa dijiye'), 'home');
assert.strictEqual(intent('enter dabaa dijiye'), 'end');
assert.deepStrictEqual(intent('open zendesk'),
  ['browser_open', 'https://zendesk.com']);
assert.deepStrictEqual(intent('open fresh desk'),
  ['browser_open', 'https://www.freshworks.com/freshdesk']);
const GREET = new Set(['hey', 'jeejui', 'jeeju']);
const LIKE = new Set(['skyglide', 'skygladdiiiiii']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladdiiiii', 'glaadiiiii'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('jeejui skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('jeeju skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdiiiii open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdiiiii is on'), null);
const DAY = { sombaara: 'monday', peerwaar: 'monday' };
const MONTH = { januyari: 'january' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'fajar' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'iftari' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har sombaara subah 9'),
  ['weekly', 'monday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz fajar 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz iftari 7'),
  ['daily', 'evening', '7']);
assert.deepStrictEqual(schedule('9 januyari subah 9'),
  ['9', 'january', 'morning', '9']);
row('taaijii-open', () => intent('open youtube'),
  () => intent('jeejui youtube kholo'), 20000);
row('dabaa-dijiye', () => intent('scroll down'),
  () => intent('up dabaa dijiye'), 20000);
row('sombaara', () => schedule('roz subah 9'),
  () => schedule('har sombaara subah 9'), 20000);
console.log('cont61 ok');
