// Cont41 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Naya tab khol do" dead-ended, pachis/twenty-five waited, trailing
// har hafte/mahine was dropped, good-morning wake was missed, and
// [monthly,1st,morning,9] bailed nil before daypart collapse: each
// miss cost a model round trip (or the wake/schedule call).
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
const STRIP = ['hey skyglide ', 'please ', 'zara ', 'sun ',
  'namaste ', 'good morning ', 'good evening '];
const COMMANDS = { 'naya tab kholo': 'cmd+t',
  'history kholo': 'cmd+y', 'scroll down': 'down',
  'volume off': 'mute', 'sound badhao': 'volume_up' };
const SITES = { youtube: 'https://www.youtube.com',
  khanacademy: 'https://www.khanacademy.org' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; } }
  if (COMMANDS[s]) return COMMANDS[s];
  for (const suf of [' khol do', ' khol'])
    if (s.endsWith(suf) && COMMANDS[s.slice(0, -suf.length) + ' kholo'])
      return COMMANDS[s.slice(0, -suf.length) + ' kholo'];
  if (s.endsWith(' dhundo')) {
    let q = s.slice(0, -7), where = 'google';
    if (q.endsWith(' youtube pe')) {
      q = q.slice(0, -11); where = 'youtube'; }
    if (q.endsWith(' ko')) q = q.slice(0, -3);
    return ['search', where, q];
  }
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
assert.strictEqual(intent('naya tab khol do'), 'cmd+t');
assert.strictEqual(intent('history khol'), 'cmd+y');
assert.deepStrictEqual(intent('namaste youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('good morning scroll down'), 'down');
assert.deepStrictEqual(intent('cats ko youtube pe dhundo'),
  ['search', 'youtube', 'cats']);
assert.strictEqual(intent('window band karo'), null);
const GREET = new Set(['hey', 'good', 'morning', 'shubh']);
const FILL = new Set(['morning', 'evening', 'prabhat']);
const LIKE = new Set(['skyglide', 'skyglight']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glite', 'glight'].includes(w[i + 1])) {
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
assert.deepStrictEqual(wake('good morning skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey skye glide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglight is on'), null);
const NUM = { pachis: '25', twenty: '20', five: '5' };
function schedule(text) {
  let p = text.split(' ').flatMap((part) => {
    const h = part.split('-');
    return h.length === 2 && h.every((x) => NUM[x]) ? h : [part];
  });
  // Daypart+hour collapse BEFORE monthly canonical (the bug).
  const daypart = { morning: 'am', evening: 'pm' };
  if (p.length >= 3 && daypart[p[p.length - 2]] &&
      /^\d{1,2}(:\d{2})?$/.test(p[p.length - 1])) {
    p[p.length - 1] += daypart[p[p.length - 2]];
    p.splice(p.length - 2, 1);
  }
  if (['weekly', 'monthly', 'yearly'].includes(p[p.length - 1]) &&
      p[0] !== p[p.length - 1])
    p = [p[p.length - 1], ...p.slice(0, -1)];
  if (p[0] === 'monthly' && /^\d+(st|nd|rd|th)$/.test(p[1] || '') &&
      /^\d{1,2}(:\d{2})?(am|pm)$/.test(p[2] || ''))
    return ['monthly', p[1], p[2]];
  if (p[p.length - 1] === 'baad') {
    let q = p.slice(0, -1);
    if (q[0] === 'twenty' && NUM[q[1]])
      q = [String(20 + Number(NUM[q[1]])), ...q.slice(2)];
    else if (NUM[q[0]]) q = [NUM[q[0]], ...q.slice(1)];
    return ['in', ...q];
  }
  return p;
}
assert.deepStrictEqual(schedule('monthly 1st morning 9'),
  ['monthly', '1st', '9am']);
assert.deepStrictEqual(schedule('pachis minute baad'),
  ['in', '25', 'minute']);
assert.deepStrictEqual(schedule('twenty-five minute baad'),
  ['in', '25', 'minute']);
row('khol-do', () => intent('naya tab kholo'),
  () => intent('naya tab khol do'), 20000);
row('namaste-open', () => intent('open youtube'),
  () => intent('namaste youtube kholo'), 20000);
row('pachis', () => schedule('25 minute baad'),
  () => schedule('pachis minute baad'), 20000);
console.log('cont41 ok');
