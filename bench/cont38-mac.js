// Cont38 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Dekho prefix, bhai tail, gaana-peeche and har-teesre/mein-ek-baar
// schedules were all missed: each miss cost a model round trip
// (or the wake call).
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
const STRIP = ['hey skyglide ', 'please ', 'zara ', 'bhai ',
  'dekho ', 'sun na '];
const TAIL = [' na', ' yaar', ' bhai', ' dost', ' ji'];
const SITES = { youtube: 'https://www.youtube.com',
  overleaf: 'https://www.overleaf.com' };
function openTarget(seg) {
  let s = seg, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of TAIL) if (s.endsWith(t)) {
      s = s.slice(0, -t.length); again = true; } }
  for (const suf of [' kholo', ' khol do'])
    if (s.endsWith(suf)) s = 'open ' + s.slice(0, -suf.length);
  if (s.startsWith('open ')) {
    const t = s.slice(5);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  return null;
}
assert.deepStrictEqual(openTarget('dekho youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(openTarget('open youtube bhai'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(openTarget('dekho unknownthing kholo'), null);
const COMMANDS = { 'gaana peeche badhao': 'previous_track',
  'sabse upar jao': 'cmd+up', 'thoda aur scroll karo': '300',
  'awaz band kar do': 'mute' };
assert.strictEqual(COMMANDS['gaana peeche badhao'], 'previous_track');
assert.strictEqual(COMMANDS['window band karo'], undefined);
const GREET = new Set(['hey', 'acha', 'dekho', 'sunna']);
const FILL = new Set(['na', 'suno', 'sun']);
function wake(text) {
  const w = text.split(' ');
  const joined = [];
  for (let i = 0; i < w.length; i++) {
    if (w[i] === 'sky' && ['glide', 'glydee', 'glidd'].includes(w[i + 1])) {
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
assert.deepStrictEqual(wake('dekho skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('acha suno skyglide'), []);
assert.strictEqual(wake('the sky glydee is on'), null);
const ORD = { doosre: '2', teesre: '3', chauthhe: '4' };
function schedule(text) {
  const p = text.split(' ');
  if (p[0] === 'har' && ORD[p[1]] && ['din', 'hafte'].includes(p[2]))
    return ['every', ORD[p[1]], p[2] === 'din' ? 'days' : 'weeks',
      ...p.slice(3)];
  if (p[1] === 'mein' && p[2] === 'ek' && p[3] === 'baar')
    return [p[0].startsWith('haft') ? 'weekly'
      : p[0] === 'saal' ? 'yearly' : 'monthly', ...p.slice(4)];
  if (p[p.length - 1] === 'mein' && p.length >= 3)
    return p[0] === 'har' ? ['every', ...p.slice(1, -1)]
      : ['in', ...p.slice(0, -1)];
  return null;
}
assert.deepStrictEqual(schedule('har teesre din subah 9'),
  ['every', '3', 'days', 'subah', '9']);
assert.deepStrictEqual(schedule('hafte mein ek baar somvaar subah 9'),
  ['weekly', 'somvaar', 'subah', '9']);
assert.deepStrictEqual(schedule('pandrah minute mein'),
  ['in', 'pandrah', 'minute']);
row('dekho-open', () => openTarget('open youtube'),
  () => openTarget('dekho youtube kholo'), 20000);
row('wake-dekho', () => wake('hey skyglide open chrome'),
  () => wake('dekho skyglide open chrome'), 20000);
console.log('cont38 ok');
