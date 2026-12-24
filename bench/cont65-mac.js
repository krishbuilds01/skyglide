// Cont65 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Chaachijiii youtube kholo", bare "home dabaa dijiyegaa",
// "har somwaaraaaa subah 9" and "roz fajarrrrr" all missed.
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
const STRIP = ['chaachijiiii ', 'maamijiiii ', 'didijiiii '];
const COMMANDS = { 'scroll down': 'down',
  'home dabaa dijiyegaa': 'home',
  'up dabaa dijiyegaa': 'up',
  'enter dabaa dijiyegaa': 'enter' };
const SITES = { youtube: 'https://www.youtube.com',
  prometheus: 'https://prometheus.io' };
const PHRASES = { 'pager duty':
    'https://www.pagerduty.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' bhabhijiiii', ' saalajiiii'])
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
assert.deepStrictEqual(intent('chaachijiiii youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('didijiiii youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down bhabhijiiii'), 'down');
assert.strictEqual(intent('scroll down saalajiiii'), 'down');
assert.strictEqual(intent('home dabaa dijiyegaa'), 'home');
assert.strictEqual(intent('up dabaa dijiyegaa'), 'up');
assert.strictEqual(intent('enter dabaa dijiyegaa'), 'enter');
assert.deepStrictEqual(intent('open prometheus'),
  ['browser_open', 'https://prometheus.io']);
assert.deepStrictEqual(intent('open pager duty'),
  ['browser_open', 'https://www.pagerduty.com']);
const GREET = new Set(['hey', 'chaachijiiii', 'maamijiiii']);
const LIKE = new Set(['skyglide', 'skygladdiiiiiiiiii']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladdiiiiiiiii', 'glaadiiiiiiiii'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('chaachijiiii skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('maamijiiii skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdiiiiiiiii open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdiiiiiiiii is on'), null);
const DAY = { somwaaraaaa: 'monday', jummawaaraaaa: 'friday' };
const MONTH = { janawariiii: 'january' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'fajarrrrr' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'iftariiiii' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har somwaaraaaa subah 9'),
  ['weekly', 'monday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz fajarrrrr 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz iftariiiii 7'),
  ['daily', 'evening', '7']);
assert.deepStrictEqual(schedule('9 janawariiii subah 9'),
  ['9', 'january', 'morning', '9']);
row('chaachijiiii-open', () => intent('open youtube'),
  () => intent('chaachijiiii youtube kholo'), 20000);
row('dabaa-dijiyegaa', () => intent('scroll down'),
  () => intent('home dabaa dijiyegaa'), 20000);
row('somwaaraaaa', () => schedule('roz subah 9'),
  () => schedule('har somwaaraaaa subah 9'), 20000);
console.log('cont65 ok');
