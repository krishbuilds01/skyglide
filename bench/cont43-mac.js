// Cont43 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Excuse me youtube kholo", "cats ke baare mein search karo",
// "har pehle somvaar", "do ghante ke baad" and "ek sau minute"
// all missed or misread: each cost a model round trip or worse.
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
const STRIP = ['hey skyglide ', 'please ', 'excuse me ',
  'listen ', 'buddy ', 'chacha '];
const COMMANDS = { 'scroll down': 'down',
  'awaz thodi badhao': 'volume_up',
  'gaana chalu karo': 'play_pause',
  'reload kar do': 'cmd+r' };
const SITES = { youtube: 'https://www.youtube.com',
  grok: 'https://grok.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' shukriya', ' buddy'])
      if (s.endsWith(t)) { s = s.slice(0, -t.length); again = true; } }
  if (s.includes('search') || s.startsWith('youtube pe '))
    s = s.replace(' ke baare mein', '').replace(' ke baare me', '');
  if (COMMANDS[s]) return COMMANDS[s];
  if (s.startsWith('kholna hai ')) s = 'open ' + s.slice(11);
  if (s.endsWith(' open karna hai'))
    s = 'open ' + s.slice(0, -15);
  if (s.startsWith('search karna hai '))
    return ['search', 'google', s.slice(17)];
  if (s.endsWith(' search karo'))
    return ['search', 'google', s.slice(0, -12)];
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
assert.deepStrictEqual(intent('excuse me youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down shukriya'), 'down');
assert.strictEqual(intent('awaz thodi badhao'), 'volume_up');
assert.deepStrictEqual(intent('kholna hai youtube'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('cats ke baare mein search karo'),
  ['search', 'google', 'cats']);
assert.deepStrictEqual(intent('search karna hai cats'),
  ['search', 'google', 'cats']);
assert.deepStrictEqual(intent('open grok'),
  ['browser_open', 'https://grok.com']);
const GREET = new Set(['hey', 'excuse', 'listen', 'buddy']);
const FILL = new Set(['me', 'buddy', 'friend']);
const LIKE = new Set(['skyglide', 'skyglyder']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glyder', 'glyders'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]) ||
      (i > 1 && FILL.has(joined[i - 1]) &&
       GREET.has(joined[i - 2])))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('excuse me skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey buddy skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glyder open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glyder is on'), null);
const NUM = { ek: '1', do: '2', bees: '20', sau: '100' };
const NTH = { pehle: 'first', aakhri: 'last' };
const DAYS = new Set(['somvaar', 'shukravaar', 'somwaar']);
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (p[i] === 'har' && NTH[p[i + 1]] && DAYS.has(p[i + 2])) {
      out.push('monthly');
    } else if (NTH[p[i]] && DAYS.has(p[i + 1])) {
      out.push(NTH[p[i]]);
    } else if (p[i] === 'ke' &&
        ['hour', 'minute', 'weekly'].includes(out[out.length - 1])) {
      // ke grammar after a unit/cadence, dropped
    } else if (p[i] === 'ghante') {
      out.push('hour');
    } else if (p[i] === 'tareekh' && NUM[p[i - 1]]) {
      out[out.length - 1] = NUM[p[i - 1]] + 'st';
    } else if (['sau', 'hundred'].includes(p[i + 1]) &&
               NUM[p[i]] && Number(NUM[p[i]]) < 10) {
      out.push(String(Number(NUM[p[i]]) * 100)); i++;
    } else if (p[i] === 'tak' || p[i] === 'dono') {
      // range-end grammar, dropped in the days set
    } else if (p[i] === 'andar') {
      out.unshift('in');
    } else out.push(NUM[p[i]] || p[i]);
  }
  return out;
}
assert.deepStrictEqual(schedule('har pehle somvaar subah 9'),
  ['monthly', 'first', 'somvaar', 'subah', '9']);
assert.deepStrictEqual(
  schedule('somvaar se shukravaar tak subah 9'),
  ['somvaar', 'se', 'shukravaar', 'subah', '9']);
assert.deepStrictEqual(schedule('do ghante ke baad'),
  ['2', 'hour', 'baad']);
assert.deepStrictEqual(schedule('30 minute ke andar'),
  ['in', '30', 'minute']);
assert.deepStrictEqual(
  schedule('mahine ki bees tareekh subah 9'),
  ['mahine', 'ki', '20st', 'subah', '9']);
assert.deepStrictEqual(schedule('ek sau minute baad'),
  ['100', 'minute', 'baad']);
row('excuse-open', () => intent('open youtube'),
  () => intent('excuse me youtube kholo'), 20000);
row('ke-baare', () => intent('cats search karo'),
  () => intent('cats ke baare mein search karo'), 20000);
row('ek-sau', () => schedule('sau minute baad'),
  () => schedule('ek sau minute baad'), 20000);
console.log('cont43 ok');
