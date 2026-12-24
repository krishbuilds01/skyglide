// Cont60 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Buaaji youtube kholo", bare "home dabaa dijiye",
// "har somabaar subah 9" and "roz seheri" all missed.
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
const STRIP = ['buaaji ', 'taaiji ', 'maulana ', 'pujari '];
const COMMANDS = { 'scroll down': 'down',
  'home dabaa dijiye': 'home',
  'end dabaa dijiye': 'end',
  'delete dabaa dena': 'delete' };
const SITES = { youtube: 'https://www.youtube.com',
  attio: 'https://attio.com' };
const PHRASES = { 'pipe drive':
    'https://www.pipedrive.com',
  'mail chimp': 'https://mailchimp.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' babaji', ' pujari', ' buaaji'])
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
assert.deepStrictEqual(intent('buaaji youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('maulana youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down babaji'), 'down');
assert.strictEqual(intent('scroll down pujari'), 'down');
assert.strictEqual(intent('home dabaa dijiye'), 'home');
assert.strictEqual(intent('end dabaa dijiye'), 'end');
assert.deepStrictEqual(intent('open attio'),
  ['browser_open', 'https://attio.com']);
assert.deepStrictEqual(intent('open pipe drive'),
  ['browser_open', 'https://www.pipedrive.com']);
const GREET = new Set(['hey', 'buaaji', 'taaiji']);
const LIKE = new Set(['skyglide', 'skygladdiiii']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladdiiii', 'glaadiiii'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('buaaji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('taaiji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdiiii open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdiiii is on'), null);
const DAY = { somabaar: 'monday', mangalabaar: 'tuesday' };
const MONTH = { maarach: 'march' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'seheri' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'iftaari' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har somabaar subah 9'),
  ['weekly', 'monday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz seheri 4'),
  ['daily', 'morning', '4']);
assert.deepStrictEqual(schedule('roz iftaari 7'),
  ['daily', 'evening', '7']);
assert.deepStrictEqual(schedule('9 maarach subah 9'),
  ['9', 'march', 'morning', '9']);
row('buaaji-open', () => intent('open youtube'),
  () => intent('buaaji youtube kholo'), 20000);
row('dabaa-dijiye', () => intent('scroll down'),
  () => intent('home dabaa dijiye'), 20000);
row('somabaar', () => schedule('roz subah 9'),
  () => schedule('har somabaar subah 9'), 20000);
console.log('cont60 ok');
