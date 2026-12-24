// Cont33 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Tab ordinal + kholo/open, counted x-form, bajao/jaao, dabao-first,
// heya/acha wake, har-weekday/ko/dedh/word-number schedules, globe
// key and prerelease-zero compare were all missed: each miss cost a
// model round trip (or the wake/update call). Old = nil.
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
const ORDINAL = { pehla: 1, doosra: 2, dusra: 2, teesra: 3, first: 1,
  second: 2, third: 3, fourth: 4, last: 9, aakhri: 9 };
function tab(segIn) {
  let seg = segIn;
  for (const s of [' khol do', ' kholo', ' khol'])
    if (seg.endsWith(s)) { seg = seg.slice(0, -s.length); break; }
  for (const p of ['go to the ', 'switch to the ', 'open the ',
                   'go to ', 'switch to ', 'goto ', 'open '])
    if (seg.startsWith(p)) { seg = seg.slice(p.length); break; }
  const w = seg.split(' ');
  if (['search', 'google', 'play', 'look'].includes(w[0])) return null;
  let n = null;
  const num = x => ORDINAL[x] ?? (/^\d+$/.test(x) ? +x : null);
  if (w.length === 2 && w[0] === 'tab') n = num(w[1]);
  else if (w.length === 2 && w[1] === 'tab') n = num(w[0]);
  else if (w.length >= 3 && w[w.length - 2] === 'tab') n = num(w.at(-1));
  return n && n >= 1 && n <= 9 ? 'cmd+' + n : null;
}
assert.strictEqual(tab('dusra tab kholo'), 'cmd+2');
assert.strictEqual(tab('open third tab'), 'cmd+3');
assert.strictEqual(tab('go to the fourth tab'), 'cmd+4');
assert.strictEqual(tab('tab 5 kholo'), 'cmd+5');
assert.strictEqual(tab('search for tab 3'), null);
assert.strictEqual(tab('open youtube'), null);

const COMMANDS = { 'volume up': ['system_key', { key: 'volume_up' }],
  'scroll down': ['scroll', { direction: 'down' }] };
function countedX(seg) {
  const w = seg.split(' ');
  let base = null, n = null;
  if (w.length >= 3 && w[w.length - 2] === 'x') {
    n = +w.at(-1); base = w.slice(0, -2).join(' ');
  } else if (w.length >= 2 && /^x\d+$/.test(w.at(-1))) {
    n = +w.at(-1).slice(1); base = w.slice(0, -1).join(' ');
  } else if (w.length >= 2 && /^\d+x$/.test(w.at(-1))) {
    n = +w.at(-1).slice(0, -1); base = w.slice(0, -1).join(' ');
  }
  if (!base || !n || n < 1 || n > 20 || !COMMANDS[base]) return null;
  const [tool, raw] = COMMANDS[base]; const args = { ...raw };
  if (tool === 'system_key') args.times = String(Math.min(16, n));
  else args.amount = String(Math.min(5000, 500 * n));
  return [tool, args];
}
assert.deepStrictEqual(countedX('volume up x3'),
  ['system_key', { key: 'volume_up', times: '3' }]);
assert.deepStrictEqual(countedX('scroll down 2x'),
  ['scroll', { direction: 'down', amount: '1000' }]);
assert.strictEqual(countedX('scroll down fox'), null);

const DAY = new Set(['somvaar', 'monday', 'shukravaar']);
const WORD = { fifteen: 15, twenty: 20, thirty: 30, bees: 20, five: 5 };
function sched(spec) {
  let p = spec.split(' ').filter(w => w !== 'baje');
  const map = { subah: 'morning', shaam: 'evening', kal: 'tomorrow',
    ghanta: 'hour', ghante: 'hour', dedh: '1.5', dhai: '2.5' };
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (p[i] === 'har' && DAY.has(p[i + 1])) {
      out.push('weekly', p[i + 1]); i++;
    } else if (p[i] === 'ko' && (DAY.has(out.at(-1))
        || ['tomorrow', 'tonight', 'parso'].includes(out.at(-1)))) {
    } else out.push(map[p[i]] ?? p[i]);
  }
  p = out;
  if (p.at(-1) === 'baad') p = ['in', ...p.slice(0, -1)];
  const tens = ['twenty', 'thirty', 'forty', 'fifty'];
  const joined = [];
  for (let i = 0; i < p.length; i++) {
    if (tens.includes(p[i]) && WORD[p[i + 1]] >= 1 && WORD[p[i + 1]] <= 9) {
      joined.push(String(WORD[p[i]] + WORD[p[i + 1]])); i++;
    } else joined.push(p[i]);
  }
  p = joined.map(w => WORD[w] ? String(WORD[w]) : w);
  if (p[0] === 'weekly' && DAY.has(p[1])) return 'weekly ' + p[1];
  if (p[0] === 'in') return p.join(' ');
  if (p[0] === 'tomorrow') return 'tomorrow ' + p.slice(1).join(' ');
  if (DAY.has(p[0])) return 'weekly ' + p[0];
  return null;
}
assert.strictEqual(sched('har somvaar subah 9 baje'), 'weekly somvaar');
assert.strictEqual(sched('somvaar ko subah 9 baje'), 'weekly somvaar');
assert.strictEqual(sched('kal ko subah 9 baje'), 'tomorrow morning 9');
assert.strictEqual(sched('dedh ghanta baad'), 'in 1.5 hour');
assert.strictEqual(sched('in twenty five minutes'), 'in 25 minutes');
assert.strictEqual(sched('bees minute baad'), 'in 20 minute');

function preNewer(a, b) {
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    if (i >= a.length) return false;
    if (i >= b.length) return true;
    const [x, y] = [a[i], b[i]];
    if (x === y) continue;
    if (/^\d+$/.test(x) && /^\d+$/.test(y)) {
      const xs = x.replace(/^0+/, ''), ys = y.replace(/^0+/, '');
      if (xs.length !== ys.length) return xs.length > ys.length;
      if (xs !== ys) return xs > ys;
      continue;
    }
    return x > y;
  }
  return false;
}
assert.strictEqual(preNewer(['beta', '01', '2'], ['beta', '1', '1']), true);
assert.strictEqual(preNewer(['beta', '1', '1'], ['beta', '01', '2']), false);

row('tab-kholo miss tax', () => COMMANDS['volume up'],
  () => { tab('volume up'); return COMMANDS['volume up']; }, 200000);
console.log('cont33 ok');
