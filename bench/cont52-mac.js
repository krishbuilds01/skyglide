// Cont52 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Amma youtube kholo", bare "baayein dabaa do",
// "har shaniwar subah 9" and "roz bhorwa" all missed:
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
const STRIP = ['amma ', 'anna ', 'akka ', 'paaji '];
const COMMANDS = { 'scroll down': 'down',
  'baayein dabaa do': 'left', 'home dabaa do': 'home',
  'esc dabao': 'esc', 'f12 dabaa do': 'f12' };
const SITES = { youtube: 'https://www.youtube.com',
  fal: 'https://fal.ai',
  openrouter: 'https://openrouter.ai' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' paaji', ' chechi', ' amma'])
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
assert.deepStrictEqual(intent('amma youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('akka youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down paaji'), 'down');
assert.strictEqual(intent('scroll down chechi'), 'down');
assert.strictEqual(intent('baayein dabaa do'), 'left');
assert.strictEqual(intent('esc dabao'), 'esc');
assert.deepStrictEqual(intent('open fal'),
  ['browser_open', 'https://fal.ai']);
const GREET = new Set(['hey', 'amma', 'anna', 'paaji']);
const LIKE = new Set(['skyglide', 'skyglyidee', 'skyglidddee']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glyidee', 'glidddee'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('amma skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('paaji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glyidee open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glyidee is on'), null);
const DAY = { shaniwar: 'saturday', chandravar: 'monday',
  raviwar: 'sunday' };
const MONTH = { janavari: 'january', oktobar: 'october' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'bhorwa' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'ratri' || p[i] === 'raat')
      out.push('night');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har shaniwar subah 9'),
  ['weekly', 'saturday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz bhorwa 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz ratri 10'),
  ['daily', 'night', '10']);
assert.deepStrictEqual(schedule('25 janavari subah 9'),
  ['25', 'january', 'morning', '9']);
row('amma-open', () => intent('open youtube'),
  () => intent('amma youtube kholo'), 20000);
row('dabaa-do', () => intent('scroll down'),
  () => intent('baayein dabaa do'), 20000);
row('shaniwar', () => schedule('roz subah 9'),
  () => schedule('har shaniwar subah 9'), 20000);
console.log('cont52 ok');
