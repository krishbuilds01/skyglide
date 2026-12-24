// Cont57 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Duplicate "google cloud" key trapped Swift sitePhrases at runtime
// (JS would silently overwrite; Swift dictionary literals trap).
// "Khala youtube kholo", bare "f5 dabado",
// "har chandravaara subah 9" and "roz nishitha" all missed.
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
const STRIP = ['khala ', 'baaji ', 'ammachi ', 'akkayya '];
const COMMANDS = { 'scroll down': 'down',
  'f5 dabado': 'f5', 'f11 dabado': 'f11',
  'page down dabado': 'pagedown', 'insert dabado': 'insert' };
const SITES = { youtube: 'https://www.youtube.com',
  porkbun: 'https://porkbun.com' };
const PHRASES = { 'google cloud':
    'https://console.cloud.google.com',
  'wp engine': 'https://wpengine.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' baaji', ' akkayya', ' khala'])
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
assert.deepStrictEqual(intent('open google cloud'),
  ['browser_open', 'https://console.cloud.google.com']);
assert.deepStrictEqual(intent('khala youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('ammachi youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down baaji'), 'down');
assert.strictEqual(intent('scroll down akkayya'), 'down');
assert.strictEqual(intent('f5 dabado'), 'f5');
assert.strictEqual(intent('page down dabado'), 'pagedown');
assert.deepStrictEqual(intent('open porkbun'),
  ['browser_open', 'https://porkbun.com']);
assert.deepStrictEqual(intent('open wp engine'),
  ['browser_open', 'https://wpengine.com']);
const GREET = new Set(['hey', 'khala', 'baaji']);
const LIKE = new Set(['skyglide', 'skygladdi']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladdi', 'glaadi'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('khala skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('baaji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdi open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdi is on'), null);
const DAY = { chandravaara: 'monday', suryavaara: 'sunday' };
const MONTH = { farvarii: 'february' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'nishitha' || p[i] === 'subah')
      out.push(p[i] === 'nishitha' ? 'night' : 'morning');
    else if (p[i] === 'pradosh' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har chandravaara subah 9'),
  ['weekly', 'monday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz nishitha 12'),
  ['daily', 'night', '12']);
assert.deepStrictEqual(schedule('roz pradosh 7'),
  ['daily', 'evening', '7']);
assert.deepStrictEqual(schedule('9 farvarii subah 9'),
  ['9', 'february', 'morning', '9']);
row('khala-open', () => intent('open youtube'),
  () => intent('khala youtube kholo'), 20000);
row('dabado', () => intent('scroll down'),
  () => intent('f5 dabado'), 20000);
row('chandravaara', () => schedule('roz subah 9'),
  () => schedule('har chandravaara subah 9'), 20000);
console.log('cont57 ok');
