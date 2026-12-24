// Cont62 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Chaachiji youtube kholo", bare "f2 dabaa dijiye",
// "har somwaara subah 9" and "roz fajarr" all missed.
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
const STRIP = ['chaachiji ', 'maamiji ', 'didii '];
const COMMANDS = { 'scroll down': 'down',
  'f2 dabaa dijiye': 'f2',
  'f12 dabaa dijiye': 'f12',
  'f5 dabaa dena': 'f5' };
const SITES = { youtube: 'https://www.youtube.com',
  coda: 'https://coda.io' };
const PHRASES = { 'survey monkey':
    'https://www.surveymonkey.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' bhabhii', ' saalaa'])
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
assert.deepStrictEqual(intent('chaachiji youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('didii youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down bhabhii'), 'down');
assert.strictEqual(intent('scroll down saalaa'), 'down');
assert.strictEqual(intent('f2 dabaa dijiye'), 'f2');
assert.strictEqual(intent('f12 dabaa dijiye'), 'f12');
assert.deepStrictEqual(intent('open coda'),
  ['browser_open', 'https://coda.io']);
assert.deepStrictEqual(intent('open survey monkey'),
  ['browser_open', 'https://www.surveymonkey.com']);
const GREET = new Set(['hey', 'chaachiji', 'maamiji']);
const LIKE = new Set(['skyglide', 'skygladdiiiiii']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladdiiiiii', 'glaadiiiiii'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('chaachiji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('maamiji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdiiiiii open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdiiiiii is on'), null);
const DAY = { somwaara: 'monday', jummewaar: 'friday' };
const MONTH = { janawari: 'january' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'fajarr' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'iftarii' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har somwaara subah 9'),
  ['weekly', 'monday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz fajarr 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz iftarii 7'),
  ['daily', 'evening', '7']);
assert.deepStrictEqual(schedule('9 janawari subah 9'),
  ['9', 'january', 'morning', '9']);
row('chaachiji-open', () => intent('open youtube'),
  () => intent('chaachiji youtube kholo'), 20000);
row('dabaa-dijiye', () => intent('scroll down'),
  () => intent('f2 dabaa dijiye'), 20000);
row('somwaara', () => schedule('roz subah 9'),
  () => schedule('har somwaara subah 9'), 20000);
console.log('cont62 ok');
