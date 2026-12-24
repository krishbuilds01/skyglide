// Cont32 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Verb-first Hinglish open/search, increase/louder commands, counted
// by-form, Hinglish tab ordinals, wake ji/skylight/sky-guide and
// Hindi weekday/parso/baad schedules were all missed: each miss cost
// a model round trip (or the wake call). Old = nil, mirrors assert new.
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

const COMMANDS = {
  'volume up': ['system_key', { key: 'volume_up' }],
  'scroll down': ['scroll', { direction: 'down' }],
  'increase volume': ['system_key', { key: 'volume_up', times: '2' }],
  'louder': ['system_key', { key: 'volume_up', times: '2' }],
  'volume badha do': ['system_key', { key: 'volume_up', times: '2' }],
  'neeche scroll': ['scroll', { direction: 'down' }],
};
const COUNT = { one: 1, two: 2, three: 3, do: 2, teen: 3 };
function counted(seg) {
  const w = seg.split(' ');
  let base = null, n = null;
  if (w.length >= 3 && w.at(-2) === 'by') {
    n = COUNT[w.at(-1)] ?? (/^\d+$/.test(w.at(-1)) ? +w.at(-1) : null);
    base = w.slice(0, -2).join(' ');
  }
  if (!base || !n || n < 1 || n > 20 || !COMMANDS[base]) return null;
  const [tool, raw] = COMMANDS[base];
  const args = { ...raw };
  if (tool === 'system_key')
    args.times = String(Math.min(16, (+(args.times ?? 1)) * n));
  else if (tool === 'scroll')
    args.amount = String(Math.min(5000, (+(args.amount ?? 500)) * n));
  return [tool, args];
}
assert.deepStrictEqual(counted('volume up by 3'),
  ['system_key', { key: 'volume_up', times: '3' }]);
assert.deepStrictEqual(counted('scroll down by three'),
  ['scroll', { direction: 'down', amount: '1500' }]);
assert.strictEqual(counted('volume up by 99'), null);

const ORDINAL = { pehla: 1, doosra: 2, teesra: 3, chautha: 4,
  paanchva: 5, chhatha: 6, saatva: 7, aathva: 8, nauva: 9, aakhri: 9 };
function tab(seg) {
  const w = seg.split(' ');
  let n = null;
  if (w.length === 2 && w[1] === 'tab') n = ORDINAL[w[0]] ?? null;
  else if (w.length === 3 && w[0] === 'tab' && w[1] === 'number')
    n = /^\d+$/.test(w[2]) ? +w[2] : null;
  return n && n >= 1 && n <= 9 ? 'cmd+' + n : null;
}
assert.strictEqual(tab('teesra tab'), 'cmd+3');
assert.strictEqual(tab('tab number 4'), 'cmd+4');
assert.strictEqual(tab('aakhri tab'), 'cmd+9');
assert.strictEqual(tab('tab number 12'), null);

function verbFirst(seg) {
  for (const p of ['kholo ', 'khol do ', 'khol '])
    if (seg.startsWith(p)) return 'open ' + seg.slice(p.length);
  for (const p of ['search karo ', 'google karo '])
    if (seg.startsWith(p)) return 'search ' + seg.slice(p.length);
  if (seg.startsWith('google pe ') && seg.endsWith(' search karo'))
    return 'search ' + seg.slice(10, -12);
  return null;
}
assert.strictEqual(verbFirst('kholo youtube'), 'open youtube');
assert.strictEqual(verbFirst('khol do chrome'), 'open chrome');
assert.strictEqual(verbFirst('search karo mr beast'), 'search mr beast');
assert.strictEqual(verbFirst('google pe cats search karo'), 'search cats');
assert.strictEqual(verbFirst('youtube kholo'), null); // old suffix path

const GREET = new Set(['hey', 'okay', 'namaste']);
const FILL = new Set(['there', 'so', 'then', 'now', 'you', 'um', 'uh',
  'please', 'ji']);
const NAME = new Set(['skyglide', 'skylight', 'skyglid']);
function wake(text) {
  const raw = text.split(' ');
  const words = [];
  for (let i = 0; i < raw.length; i++) {
    if (raw[i] === 'sky' && ['glide', 'light', 'guide'].includes(raw[i + 1])) {
      words.push('skyglide'); i++;
    } else words.push(raw[i]);
  }
  const call = words.findIndex((w, i) => NAME.has(w) && (i === 0
    || GREET.has(words[i - 1])
    || (i > 1 && FILL.has(words[i - 1]) && GREET.has(words[i - 2]))));
  return call < 0 ? null : words.slice(call + 1);
}
assert.deepStrictEqual(wake('okay ji skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey skylight open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky guide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skylight is on'), null);

const DAY = { somvaar: 2, mangalvaar: 3, budhvaar: 4, guruvaar: 5,
  shukravaar: 6, shanivaar: 7, ravivaar: 1 };
function sched(spec) {
  let p = spec.split(' ').filter(w => w !== 'baje');
  const map = { subah: 'morning', shaam: 'evening', kal: 'tomorrow',
    agle: 'next', ek: '1', ghante: 'hour', ghanta: 'hour',
    aadha: 'half' };
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (p[i] === 'har' && ['hafte', 'hafta'].includes(p[i + 1])) {
      out.push('weekly'); i++;
    } else if (p[i] === 'har' && ['ghante', 'ghanta'].includes(p[i + 1])) {
      out.push('every', 'hour'); i++;
    } else if (p[i] === 'har' && ['mahine', 'mahina'].includes(p[i + 1])) {
      out.push('monthly'); i++;
    } else if (['tareekh', 'tarikh'].includes(p[i])) {
      if (/^\d+$/.test(out.at(-1) ?? '')) out[out.length - 1] += 'st';
    } else out.push(map[p[i]] ?? p[i]);
  }
  p = out;
  if (p.at(-1) === 'baad') p = ['in', ...p.slice(0, -1)];
  if (p[0] === 'parso' && p.length >= 2) return 'onceIn2d ' + p.slice(1).join(' ');
  if (p[0] === 'weekly' && DAY[p[1]]) return 'weekly ' + DAY[p[1]];
  if (p[0] === 'next' && DAY[p[1]]) return 'onceDay ' + DAY[p[1]];
  if (p.join(' ') === 'every hour') return 'every 1h';
  if (p[0] === 'in') return p.join(' ');
  if (p[0] === 'monthly' && /^\d+st$/.test(p[1] ?? '')) return 'monthly ' + p[1];
  if (p[0] === 'next' && p[1] === 'hafte') return 'next week';
  return null;
}
assert.strictEqual(sched('agle somvaar subah 9 baje'), 'onceDay 2');
assert.strictEqual(sched('har hafte shukravaar shaam 6 baje'), 'weekly 6');
assert.strictEqual(sched('parso subah 9 baje'), 'onceIn2d morning 9');
assert.strictEqual(sched('har ghante'), 'every 1h');
assert.strictEqual(sched('30 minute baad'), 'in 30 minute');
assert.strictEqual(sched('ek ghante baad'), 'in 1 hour');
assert.strictEqual(sched('aadha ghanta baad'), 'in half hour');
assert.strictEqual(sched('har mahine 1 tareekh 9am'), 'monthly 1st');

// Miss tax: the new checks on a plain command stay sub-microsecond.
row('verb-first miss tax', () => COMMANDS['volume up'],
  () => { verbFirst('volume up'); return COMMANDS['volume up']; }, 200000);
console.log('cont32 ok');
