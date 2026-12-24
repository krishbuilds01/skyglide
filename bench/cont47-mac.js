// Cont47 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Chachaji youtube kholo", bare "bookmark karo",
// "mahine ke paanchve din" and "roz subeh" all missed:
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
const STRIP = ['chachaji ', 'dadi ', 'bua ', 'beti '];
const COMMANDS = { 'scroll down': 'down',
  find: 'cmd+f', bookmark: 'cmd+d',
  'bookmark karo': 'cmd+d',
  'address bar kholo': 'cmd+l' };
const SITES = { youtube: 'https://www.youtube.com',
  flow: 'https://labs.google/flow',
  luma: 'https://lumalabs.ai' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' bua', ' tauji'])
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
assert.deepStrictEqual(intent('chachaji youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('beti youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down bua'), 'down');
assert.strictEqual(intent('find'), 'cmd+f');
assert.strictEqual(intent('bookmark karo'), 'cmd+d');
assert.strictEqual(intent('address bar kholo'), 'cmd+l');
assert.deepStrictEqual(intent('open flow'),
  ['browser_open', 'https://labs.google/flow']);
const GREET = new Set(['hey', 'chachaji', 'dadi', 'bua',
  'beti']);
const LIKE = new Set(['skyglide', 'skygliid', 'skyglidd']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glyide'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('chachaji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('beti skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glyide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glyide is on'), null);
const NUM = { iksaath: '61', baasath: '62' };
const DOM = { paanchve: '5th', dasve: '10th' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (DOM[p[i]] && out[out.length - 1] === 'monthly' &&
        p[i + 1] === 'din') {
      out.push(DOM[p[i]]); i++;
    } else if (p[i] === 'mahine') out.push('monthly');
    else if (p[i] === 'subeh' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'saanjh') out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'ke' &&
        out[out.length - 1] === 'monthly') {
      // ke is grammar there
    } else out.push(NUM[p[i]] || p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('mahine ke paanchve din subah 9'),
  ['monthly', '5th', 'morning', '9']);
assert.deepStrictEqual(schedule('roz subeh 9'),
  ['daily', 'morning', '9']);
assert.deepStrictEqual(schedule('roz saanjh 6'),
  ['daily', 'evening', '6']);
assert.deepStrictEqual(schedule('iksaath minute baad'),
  ['61', 'minute', 'baad']);
row('chachaji-open', () => intent('open youtube'),
  () => intent('chachaji youtube kholo'), 20000);
row('bookmark-karo', () => intent('scroll down'),
  () => intent('bookmark karo'), 20000);
row('paanchve-din', () => schedule('mahine subah 9'),
  () => schedule('mahine ke paanchve din subah 9'), 20000);
console.log('cont47 ok');
