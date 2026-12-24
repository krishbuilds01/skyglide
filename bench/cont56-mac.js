// Cont55 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Nanaaji youtube kholo", bare "f1 dabado",
// "har ravivaara subah 9" and "roz madhyaratri" all missed:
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
const STRIP = ['nanaaji ', 'saheli ', 'ilayachan ', 'thakurani '];
const COMMANDS = { 'scroll down': 'down',
  'f1 dabado': 'f1', 'up dabado': 'up',
  'pageup daba do': 'pageup', 'insert daba do': 'insert' };
const SITES = { youtube: 'https://www.youtube.com',
  bluehost: 'https://www.bluehost.com',
  heroku: 'https://www.heroku.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' thakurani', ' pisi', ' nanaaji'])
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
assert.deepStrictEqual(intent('nanaaji youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('ilayachan youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down thakurani'), 'down');
assert.strictEqual(intent('scroll down pisi'), 'down');
assert.strictEqual(intent('f1 dabado'), 'f1');
assert.strictEqual(intent('pageup daba do'), 'pageup');
assert.deepStrictEqual(intent('open bluehost'),
  ['browser_open', 'https://www.bluehost.com']);
const GREET = new Set(['hey', 'nanaaji', 'saheli']);
const LIKE = new Set(['skyglide', 'skygladd', 'skyglaiidde']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladd', 'glaiidde'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('nanaaji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('saheli skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladd open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladd is on'), null);
const DAY = { ravivaara: 'sunday', bhanuvaar: 'tuesday',
  jumma: 'friday' };
const MONTH = { aktobar: 'october', aktobhar: 'october' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'madhyaratri' || p[i] === 'subah')
      out.push(p[i] === 'madhyaratri' ? 'night' : 'morning');
    else if (p[i] === 'ardharatri' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har ravivaara subah 9'),
  ['weekly', 'sunday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz madhyaratri 12'),
  ['daily', 'night', '12']);
assert.deepStrictEqual(schedule('roz ardharatri 12'),
  ['daily', 'evening', '12']);
assert.deepStrictEqual(schedule('9 aktobar subah 9'),
  ['9', 'october', 'morning', '9']);
row('nanaaji-open', () => intent('open youtube'),
  () => intent('nanaaji youtube kholo'), 20000);
row('dabado', () => intent('scroll down'),
  () => intent('f1 dabado'), 20000);
row('ravivaara', () => schedule('roz subah 9'),
  () => schedule('har ravivaara subah 9'), 20000);
console.log('cont56 ok');
