// Cont45 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Papa youtube kholo", "paste kar do", "mahine ke pehle din",
// "kal ki subah" and "roz aadhi raat ko" all missed: each cost a
// model round trip or worse.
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
const STRIP = ['papa ', 'mummy ', 'behen ', 'chotu ', 'raja '];
const COMMANDS = { 'scroll down': 'down',
  'paste kar do': 'cmd+v', 'save kar do': 'cmd+s',
  'poora select karo': 'cmd+a' };
const SITES = { youtube: 'https://www.youtube.com',
  sora: 'https://sora.chatgpt.com',
  kling: 'https://klingai.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' chotu', ' raja'])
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
assert.deepStrictEqual(intent('papa youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('raja youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down chotu'), 'down');
assert.strictEqual(intent('paste kar do'), 'cmd+v');
assert.strictEqual(intent('poora select karo'), 'cmd+a');
assert.deepStrictEqual(intent('open sora'),
  ['browser_open', 'https://sora.chatgpt.com']);
const GREET = new Set(['hey', 'papa', 'mummy', 'behen',
  'chotu', 'raja']);
const LIKE = new Set(['skyglide', 'skygliide', 'skyglede']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glede', 'gliide'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('papa skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('raja skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glede open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glede is on'), null);
const NUM = { paintees: '35', chhattees: '36' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (['pehle', 'pehla'].includes(p[i]) &&
        out[out.length - 1] === 'monthly' &&
        p[i + 1] === 'din') {
      out.push('1st'); i++;
    } else if (p[i] === 'ki' &&
        ['monthly', 'tomorrow', 'tonight', 'somvaar']
          .includes(out[out.length - 1])) {
      // ki is grammar there
    } else if (p[i] === 'ko' &&
        ['midnight', 'noon'].includes(out[out.length - 1])) {
      // ko is grammar there
    } else if (p[i] === 'aadhi' && p[i + 1] === 'raat') {
      out.push('midnight'); i++;
    } else if (p[i] === 'bhar' &&
        ['week', 'month', 'monthly', 'day']
          .includes(out[out.length - 1])) {
      if (out[out.length - 1] === 'monthly')
        out[out.length - 1] = 'month';
      out.splice(out.length - 1, 0, '1');
    } else if (p[i] === 'mahine') out.push('monthly');
    else if (p[i] === 'kal') out.push('tomorrow');
    else if (p[i] === 'aaj') out.push('tonight');
    else if (p[i] === 'din') out.push('day');
    else if (p[i] === 'sanjh') out.push('evening');
    else if (p[i] === 'subah') out.push('morning');
    else if (p[i] === 'raat') out.push('night');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'ke' &&
        out[out.length - 1] === 'monthly') {
      // ke is grammar there
    } else out.push(NUM[p[i]] || p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('mahine ke pehle din subah 9'),
  ['monthly', '1st', 'morning', '9']);
assert.deepStrictEqual(schedule('kal ki subah 9'),
  ['tomorrow', 'morning', '9']);
assert.deepStrictEqual(schedule('aaj ki raat 9'),
  ['tonight', 'night', '9']);
assert.deepStrictEqual(schedule('roz aadhi raat ko'),
  ['daily', 'midnight']);
assert.deepStrictEqual(schedule('din bhar baad'),
  ['1', 'day', 'baad']);
assert.deepStrictEqual(schedule('roz sanjh 6'),
  ['daily', 'evening', '6']);
assert.deepStrictEqual(schedule('paintees minute baad'),
  ['35', 'minute', 'baad']);
row('papa-open', () => intent('open youtube'),
  () => intent('papa youtube kholo'), 20000);
row('paste-kar-do', () => intent('scroll down'),
  () => intent('paste kar do'), 20000);
row('pehle-din', () => schedule('mahine subah 9'),
  () => schedule('mahine ke pehle din subah 9'), 20000);
console.log('cont45 ok');
