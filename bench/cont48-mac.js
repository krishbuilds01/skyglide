// Cont48 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Chachi youtube kholo", bare "back karo",
// "mahine ke gyarahve din" and "roz prabhat" all missed:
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
const STRIP = ['chachi ', 'taiji ', 'jijaji ', 'phuphi '];
const COMMANDS = { 'scroll down': 'down',
  'back karo': 'go_back', 'forward karo': 'go_forward',
  'new tab kholo': 'cmd+t', 'find next': 'cmd+g',
  'reader mode': 'cmd+shift+r' };
const SITES = { youtube: 'https://www.youtube.com',
  veed: 'https://www.veed.io',
  opus: 'https://www.opus.pro' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' phuphi', ' dada', ' didi'])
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
assert.deepStrictEqual(intent('chachi youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('jijaji youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down phuphi'), 'down');
assert.strictEqual(intent('scroll down dada'), 'down');
assert.strictEqual(intent('back karo'), 'go_back');
assert.strictEqual(intent('new tab kholo'), 'cmd+t');
assert.strictEqual(intent('find next'), 'cmd+g');
assert.deepStrictEqual(intent('open veed'),
  ['browser_open', 'https://www.veed.io']);
const GREET = new Set(['hey', 'chachi', 'taiji', 'jijaji']);
const LIKE = new Set(['skyglide', 'skyglydd', 'skygliddee']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glydd'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('chachi skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('jijaji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glydd open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glydd is on'), null);
const NUM = { chhiyaasaath: '66', pachhaasi: '85' };
const DOM = { gyarahve: '11th', beesve: '20th',
  ikteesve: '31st' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (DOM[p[i]] && out[out.length - 1] === 'monthly' &&
        p[i + 1] === 'din') {
      out.push(DOM[p[i]]); i++;
    } else if (p[i] === 'mahine') out.push('monthly');
    else if (p[i] === 'prabhat' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'godhuli') out.push('evening');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'ke' &&
        out[out.length - 1] === 'monthly') {
      // ke is grammar there
    } else out.push(NUM[p[i]] || p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('mahine ke gyarahve din subah 9'),
  ['monthly', '11th', 'morning', '9']);
assert.deepStrictEqual(schedule('roz prabhat 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz godhuli 6'),
  ['daily', 'evening', '6']);
assert.deepStrictEqual(schedule('chhiyaasaath minute baad'),
  ['66', 'minute', 'baad']);
row('chachi-open', () => intent('open youtube'),
  () => intent('chachi youtube kholo'), 20000);
row('back-karo', () => intent('scroll down'),
  () => intent('back karo'), 20000);
row('gyarahve-din', () => schedule('mahine subah 9'),
  () => schedule('mahine ke gyarahve din subah 9'), 20000);
console.log('cont48 ok');
