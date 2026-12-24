// Cont46 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Papaji youtube kholo", bare "paste karo", "mahine ke doosre din"
// and "roz subha" all missed: each cost a model round trip or worse.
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
const STRIP = ['papaji ', 'mummyji ', 'bhabhi ', 'beta '];
const COMMANDS = { 'scroll down': 'down',
  paste: 'cmd+v', 'paste karo': 'cmd+v',
  'save karo': 'cmd+s', 'back jao': 'go_back' };
const SITES = { youtube: 'https://www.youtube.com',
  hailuo: 'https://hailuoai.video',
  higgsfield: 'https://higgsfield.ai' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' mummyji', ' beta'])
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
assert.deepStrictEqual(intent('papaji youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('beta youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down mummyji'), 'down');
assert.strictEqual(intent('paste'), 'cmd+v');
assert.strictEqual(intent('paste karo'), 'cmd+v');
assert.strictEqual(intent('back jao'), 'go_back');
assert.deepStrictEqual(intent('open hailuo'),
  ['browser_open', 'https://hailuoai.video']);
const GREET = new Set(['hey', 'papaji', 'mummyji', 'bhabhi',
  'beta']);
const LIKE = new Set(['skyglide', 'skyglyid', 'skyglideee']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glyid'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('papaji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('beta skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glyid open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glyid is on'), null);
const NUM = { bayalees: '42', paitaalees: '45' };
const DOM = { pehle: '1st', doosre: '2nd', teesre: '3rd' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (DOM[p[i]] && out[out.length - 1] === 'monthly' &&
        p[i + 1] === 'din') {
      out.push(DOM[p[i]]); i++;
    } else if (p[i] === 'mahine') out.push('monthly');
    else if (p[i] === 'subha' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'shyam') out.push('evening');
    else if (p[i] === 'dopahr') out.push('afternoon');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'ke' &&
        out[out.length - 1] === 'monthly') {
      // ke is grammar there
    } else out.push(NUM[p[i]] || p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('mahine ke doosre din subah 9'),
  ['monthly', '2nd', 'morning', '9']);
assert.deepStrictEqual(schedule('roz subha 9'),
  ['daily', 'morning', '9']);
assert.deepStrictEqual(schedule('roz shyam 6'),
  ['daily', 'evening', '6']);
assert.deepStrictEqual(schedule('bayalees minute baad'),
  ['42', 'minute', 'baad']);
row('papaji-open', () => intent('open youtube'),
  () => intent('papaji youtube kholo'), 20000);
row('paste-karo', () => intent('scroll down'),
  () => intent('paste karo'), 20000);
row('doosre-din', () => schedule('mahine subah 9'),
  () => schedule('mahine ke doosre din subah 9'), 20000);
console.log('cont46 ok');
