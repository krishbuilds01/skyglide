// Cont51 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Behna youtube kholo", bare "enter dabaa do",
// "har somwar subah 9" and "roz ardharaatri" all missed:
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
const STRIP = ['behna ', 'captain ', 'ustad ', 'baba '];
const COMMANDS = { 'scroll down': 'down',
  'enter dabaa do': 'enter', 'f5 dabaa do': 'f5',
  'upar dabao': 'up', 'neeche dabao': 'down' };
const SITES = { youtube: 'https://www.youtube.com',
  firefly: 'https://firefly.adobe.com',
  replicate: 'https://replicate.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' baba', ' mataji', ' naniji'])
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
assert.deepStrictEqual(intent('behna youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('ustad youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down baba'), 'down');
assert.strictEqual(intent('scroll down mataji'), 'down');
assert.strictEqual(intent('enter dabaa do'), 'enter');
assert.strictEqual(intent('upar dabao'), 'up');
assert.deepStrictEqual(intent('open firefly'),
  ['browser_open', 'https://firefly.adobe.com']);
const GREET = new Set(['hey', 'behna', 'captain', 'ustad']);
const LIKE = new Set(['skyglide', 'skygliidee', 'skyglyiddee']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gliidee', 'glyiddee'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('behna skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('captain skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gliidee open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gliidee is on'), null);
const DAY = { somwar: 'monday', shukkarvaar: 'friday',
  budhwar: 'wednesday' };
const MONTH = { janwari: 'january', sitamber: 'september' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'ardharaatri' || p[i] === 'raat')
      out.push('night');
    else if (p[i] === 'dawn' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har somwar subah 9'),
  ['weekly', 'monday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz ardharaatri 12'),
  ['daily', 'night', '12']);
assert.deepStrictEqual(schedule('roz dawn 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('25 janwari subah 9'),
  ['25', 'january', 'morning', '9']);
row('behna-open', () => intent('open youtube'),
  () => intent('behna youtube kholo'), 20000);
row('dabaa-do', () => intent('scroll down'),
  () => intent('enter dabaa do'), 20000);
row('somwar', () => schedule('roz subah 9'),
  () => schedule('har somwar subah 9'), 20000);
console.log('cont51 ok');
