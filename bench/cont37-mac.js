// Cont37 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Zara/bhai prefixes, chhota spelling, thoda/zyada scroll, Indian
// sites and har-minute schedules were all missed: each miss cost a
// model round trip (or the wake call).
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
const STRIP = ['hey skyglide ', 'please ', 'just ',
  'zara ', 'bhai ', 'arre ', 'oye ', 'suno '];
const SITES = { youtube: 'https://www.youtube.com',
  cricbuzz: 'https://www.cricbuzz.com',
  jiosaavn: 'https://www.jiosaavn.com' };
function openTarget(seg) {
  let s = seg, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; } }
  for (const suf of [' kholo', ' khol do'])
    if (s.endsWith(suf)) s = 'open ' + s.slice(0, -suf.length);
  if (s.startsWith('open ')) {
    const t = s.slice(5);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  return null;
}
assert.deepStrictEqual(openTarget('zara youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(openTarget('open cricbuzz'),
  ['browser_open', 'https://www.cricbuzz.com']);
assert.strictEqual(openTarget('zara unknownthing kholo'), null);
const COMMANDS = { 'chhota karo': 'cmd+-', 'bada kar do': 'cmd+=',
  'awaz upar karo': 'volume_up', 'thoda scroll karo': '300',
  'tab naya kholo': 'cmd+t' };
assert.strictEqual(COMMANDS['chhota karo'], 'cmd+-');
assert.strictEqual(COMMANDS['window band karo'], undefined);
const GREET = new Set(['hey', 'bhaiya', 'zara']);
const FILL = new Set(['zara', 'bhaiya']);
function wake(text) {
  const w = text.split(' ');
  const joined = [];
  for (let i = 0; i < w.length; i++) {
    if (w[i] === 'sky' && ['glide', 'lights'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.indexOf('skyglide');
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1])) return joined.slice(i + 1);
  if (i > 1 && FILL.has(joined[i - 1]) && GREET.has(joined[i - 2]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('bhaiya skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky lights open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky lights are on'), null);
function schedule(text) {
  const p = text.split(' ');
  if (p[0] === 'har' && p[2] === 'minute') return ['every', p[1], 'minutes'];
  if (p[0] === 'har' && p[1] === 'minute') return ['every', 'minute'];
  if (p[0] === 'har' && p[1] === 'saal') return ['yearly', ...p.slice(2)];
  if (p.slice(0, 3).join(' ') === 'hafte ke din')
    return ['weekdays', ...p.slice(3)];
  if (p[0] === 'har' && p[1] === 'doosre' && p[2] === 'din')
    return ['every', '2', 'days', ...p.slice(3)];
  return null;
}
assert.deepStrictEqual(schedule('har pandrah minute'),
  ['every', 'pandrah', 'minutes']);
assert.deepStrictEqual(schedule('hafte ke din subah 9'),
  ['weekdays', 'subah', '9']);
row('zara-open', () => openTarget('open youtube'),
  () => openTarget('zara youtube kholo'), 20000);
row('wake-bhaiya', () => wake('hey skyglide open chrome'),
  () => wake('bhaiya skyglide open chrome'), 20000);
console.log('cont37 ok');
