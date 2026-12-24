// Cont53 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Aai youtube kholo", bare "up dabaa do",
// "har bhanuvar subah 9" and "roz bhinsar" all missed:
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
const STRIP = ['aai ', 'bhua ', 'veer ', 'praji '];
const COMMANDS = { 'scroll down': 'down',
  'up dabaa do': 'up', 'left dabaa do': 'left',
  'f2 dabaa do': 'f2', 'f11 dabaa do': 'f11' };
const SITES = { youtube: 'https://www.youtube.com',
  flyio: 'https://fly.io',
  hetzner: 'https://www.hetzner.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' praji', ' paati', ' aai'])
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
assert.deepStrictEqual(intent('aai youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('veer youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down praji'), 'down');
assert.strictEqual(intent('scroll down paati'), 'down');
assert.strictEqual(intent('up dabaa do'), 'up');
assert.strictEqual(intent('f2 dabaa do'), 'f2');
assert.deepStrictEqual(intent('open flyio'),
  ['browser_open', 'https://fly.io']);
const GREET = new Set(['hey', 'aai', 'bhua', 'praji']);
const LIKE = new Set(['skyglide', 'skygliidd', 'skyglaydd']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gliidd', 'glaydd'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('aai skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('praji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gliidd open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gliidd is on'), null);
const DAY = { bhanuvar: 'sunday', sombar: 'monday',
  jumerat: 'thursday' };
const MONTH = { sephtambar: 'september', decembar: 'december' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'bhinsar' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'andhera' || p[i] === 'raat')
      out.push('night');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har bhanuvar subah 9'),
  ['weekly', 'sunday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz bhinsar 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz andhera 10'),
  ['daily', 'night', '10']);
assert.deepStrictEqual(schedule('25 sephtambar subah 9'),
  ['25', 'september', 'morning', '9']);
row('aai-open', () => intent('open youtube'),
  () => intent('aai youtube kholo'), 20000);
row('dabaa-do', () => intent('scroll down'),
  () => intent('up dabaa do'), 20000);
row('bhanuvar', () => schedule('roz subah 9'),
  () => schedule('har bhanuvar subah 9'), 20000);
console.log('cont53 ok');
