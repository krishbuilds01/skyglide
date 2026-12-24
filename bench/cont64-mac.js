// Cont64 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Chaachijiii youtube kholo", bare "home dabaa dijiyega",
// "har somwaaraaa subah 9" and "roz fajarrrr" all missed.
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
const STRIP = ['chaachijiii ', 'maamijiii ', 'didijiii '];
const COMMANDS = { 'scroll down': 'down',
  'home dabaa dijiyega': 'home',
  'up dabaa dijiyega': 'up',
  'enter dabaa dijiyega': 'enter' };
const SITES = { youtube: 'https://www.youtube.com',
  mixpanel: 'https://mixpanel.com' };
const PHRASES = { 'mix panel':
    'https://mixpanel.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' bhabhijiii', ' saalajiii'])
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
assert.deepStrictEqual(intent('chaachijiii youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('didijiii youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down bhabhijiii'), 'down');
assert.strictEqual(intent('scroll down saalajiii'), 'down');
assert.strictEqual(intent('home dabaa dijiyega'), 'home');
assert.strictEqual(intent('up dabaa dijiyega'), 'up');
assert.strictEqual(intent('enter dabaa dijiyega'), 'enter');
assert.deepStrictEqual(intent('open mixpanel'),
  ['browser_open', 'https://mixpanel.com']);
assert.deepStrictEqual(intent('open mix panel'),
  ['browser_open', 'https://mixpanel.com']);
const GREET = new Set(['hey', 'chaachijiii', 'maamijiii']);
const LIKE = new Set(['skyglide', 'skygladdiiiiiiii']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'gladdiiiiiiii', 'glaadiiiiiiii'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('chaachijiii skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('maamijiii skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdiiiiiiii open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdiiiiiiii is on'), null);
const DAY = { somwaaraaa: 'monday', jummawaaraaa: 'friday' };
const MONTH = { janawariii: 'january' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (MONTH[p[i]]) out.push(MONTH[p[i]]);
    else if (p[i] === 'fajarrrr' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'iftariiii' || p[i] === 'shaam')
      out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('har somwaaraaa subah 9'),
  ['weekly', 'monday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz fajarrrr 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz iftariiii 7'),
  ['daily', 'evening', '7']);
assert.deepStrictEqual(schedule('9 janawariii subah 9'),
  ['9', 'january', 'morning', '9']);
row('chaachijiii-open', () => intent('open youtube'),
  () => intent('chaachijiii youtube kholo'), 20000);
row('dabaa-dijiyega', () => intent('scroll down'),
  () => intent('home dabaa dijiyega'), 20000);
row('somwaaraaa', () => schedule('roz subah 9'),
  () => schedule('har somwaaraaa subah 9'), 20000);
console.log('cont64 ok');
