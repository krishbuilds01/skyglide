// Cont50 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Nana youtube kholo", bare "f5 dabao",
// "har biraspati subah 9" and "roz fajr" all missed:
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
const STRIP = ['nana ', 'kaka ', 'tau ', 'munna '];
const COMMANDS = { 'scroll down': 'down',
  'f5 dabao': 'f5', 'delete dabao': 'delete',
  'page down dabao': 'page down' };
const SITES = { youtube: 'https://www.youtube.com',
  deepai: 'https://deepai.org',
  writesonic: 'https://writesonic.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' munni', ' babu', ' kaki'])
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
assert.deepStrictEqual(intent('nana youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('tau youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down munni'), 'down');
assert.strictEqual(intent('scroll down babu'), 'down');
assert.strictEqual(intent('f5 dabao'), 'f5');
assert.strictEqual(intent('delete dabao'), 'delete');
assert.deepStrictEqual(intent('open deepai'),
  ['browser_open', 'https://deepai.org']);
const GREET = new Set(['hey', 'nana', 'kaka', 'tau']);
const LIKE = new Set(['skyglide', 'skyglydde', 'skyglaydee']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glydde', 'glaydee'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('nana skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('kaka skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glydde open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glydde is on'), null);
const DAY = { biraspati: 'thursday', sanichar: 'saturday',
  aitwaar: 'sunday' };
const DOM = { terahven: '13th', ikteesven: '31st' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (DOM[p[i]] && out[out.length - 1] === 'monthly' &&
        p[i + 1] === 'din') {
      out.push(DOM[p[i]]); i++;
    } else if (p[i] === 'mahine') out.push('monthly');
    else if (p[i] === 'fajr' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'maghrib') out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else if (p[i] === 'ke' &&
        out[out.length - 1] === 'monthly') {
      // ke is grammar there
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('mahine ke terahven din subah 9'),
  ['monthly', '13th', 'morning', '9']);
assert.deepStrictEqual(schedule('har biraspati subah 9'),
  ['weekly', 'thursday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz fajr 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz maghrib 6'),
  ['daily', 'evening', '6']);
row('nana-open', () => intent('open youtube'),
  () => intent('nana youtube kholo'), 20000);
row('f5-dabao', () => intent('scroll down'),
  () => intent('f5 dabao'), 20000);
row('biraspati', () => schedule('roz subah 9'),
  () => schedule('har biraspati subah 9'), 20000);
console.log('cont50 ok');
