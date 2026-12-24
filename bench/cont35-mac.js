// Cont35 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Karo-on-command, na/yaar tail, split/hyphen names, youtube-pe
// search-karo query, play-karo, salaam/ram wake, har-subah and
// din/hafte/mahine-baad schedules were all missed: each miss cost
// a model round trip (or the wake/stop call). Old = nil.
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

const COMMANDS = { 'scroll down': ['scroll', 'down'],
  'volume up': ['system_key', 'volume_up'] };
const TAIL = [' please', ' na', ' toh', ' yaar'];
function stripTail(seg) {
  let stripped = true;
  while (stripped) {
    stripped = false;
    for (const t of TAIL)
      if (seg.endsWith(t)) { seg = seg.slice(0, -t.length); stripped = true; }
  }
  return seg;
}
function command(segIn) {
  const seg = stripTail(segIn);
  if (COMMANDS[seg]) return COMMANDS[seg];
  for (const s of [' kar do', ' karo'])
    if (seg.endsWith(s) && COMMANDS[seg.slice(0, -s.length)])
      return COMMANDS[seg.slice(0, -s.length)];
  return null;
}
assert.deepStrictEqual(command('scroll down karo'), ['scroll', 'down']);
assert.deepStrictEqual(command('volume up kar do'),
  ['system_key', 'volume_up']);
assert.deepStrictEqual(command('scroll down yaar'), ['scroll', 'down']);
assert.strictEqual(command('window band karo'), null);

const SITES = { youtube: 'https://www.youtube.com',
  chatgpt: 'https://chatgpt.com' };
const PHRASES = { 'you tube': SITES.youtube, 'chat gpt': SITES.chatgpt };
const APPS = new Set(['whatsapp', 'whats app', 'vscode']);
function openTarget(seg) {
  if (!seg.startsWith('open ')) return null;
  const target = stripTail(seg.slice(5));
  if (PHRASES[target]) return ['browser_open', PHRASES[target]];
  if (SITES[target]) return ['browser_open', SITES[target]];
  if (target.includes('-') && !target.includes('.')) {
    const joined = target.replaceAll('-', '');
    if (SITES[joined]) return ['browser_open', SITES[joined]];
    if (APPS.has(joined)) return ['open_app', joined];
  }
  if (APPS.has(target)) return ['open_app', target];
  return null;
}
assert.deepStrictEqual(openTarget('open you tube'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(openTarget('open you-tube'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(openTarget('open youtube na'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(openTarget('open whats app'),
  ['open_app', 'whats app']);
assert.strictEqual(openTarget('open my-site.com'), null);

// Site-first verb-first: query drops the verb, keeps the site.
function peSearch(seg) {
  for (const [p, site] of [['youtube pe ', 'youtube'],
                           ['google pe ', 'google']]) {
    if (!seg.startsWith(p)) continue;
    let q = seg.slice(p.length);
    for (const s of [' chalao', ' search kar do', ' search karo'])
      if (q.endsWith(s)) q = q.slice(0, -s.length);
    for (const v of ['search kar do ', 'search karo ', 'search ',
                     'play karo ', 'play ', 'chalao '])
      if (q.startsWith(v)) { q = q.slice(v.length); break; }
    return q ? [site, q] : null;
  }
  for (const p of ['play karo ', 'play kar do ', 'chalao ', 'lagao '])
    if (seg.startsWith(p)) {
      const q = seg.slice(p.length);
      return q && !['gaana', 'video', 'music', 'song'].includes(q)
        ? ['youtube', q] : null;
    }
  return null;
}
assert.deepStrictEqual(peSearch('youtube pe search karo cats'),
  ['youtube', 'cats']);
assert.deepStrictEqual(peSearch('play karo arijit'),
  ['youtube', 'arijit']);
assert.deepStrictEqual(peSearch('chalao arijit'), ['youtube', 'arijit']);
assert.strictEqual(peSearch('play karo gaana'), null);

const GREET = new Set(['hey', 'salaam', 'adaab', 'ram']);
const SOUNDS = new Set(['skyglide', 'skygliding', 'skyglydes']);
function wake(text) {
  const w = text.split(' ');
  for (let i = 0; i < w.length; i++)
    if (SOUNDS.has(w[i]) && (i === 0 || GREET.has(w[i - 1])))
      return w.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('salaam skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('ram ram skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey skygliding open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skygliding is fun'), null);

// Schedule mapping mirror: hinglish words -> canonical shape.
const DAYPART = { subah: 'morning', shaam: 'evening', raat: 'night' };
const DAY = { somvaar: 'monday' };
const NUM = { ek: '1', do: '2' };
function sched(text) {
  const parts = text.split(' ').filter(p => p !== 'baje');
  const mapped = [];
  for (let i = 0; i < parts.length; i++) {
    const p = parts[i];
    if (p === 'har' && DAYPART[parts[i + 1]]) mapped.push('daily');
    else if (p === 'agle') mapped.push('next');
    else if (p === 'is') mapped.push('this');
    else if (p === 'din') mapped.push('day');
    else if (p === 'hafte') mapped.push('week');
    else if (p === 'mahine')
      mapped.push(NUM[mapped.at(-1)] || /^\d+$/.test(mapped.at(-1) || '')
        || parts[i + 1] === 'baad' ? 'month' : 'monthly');
    else if (p === 'baad') mapped.unshift('in');
    else mapped.push(DAYPART[p] ?? DAY[p] ?? p);
  }
  if (mapped[0] === 'next' && mapped[1] === 'week' && DAY[mapped[2]]
      || mapped[0] === 'next' && mapped[1] === 'week'
        && mapped[2] === 'monday')
    mapped.splice(1, 1);
  return mapped.join(' ');
}
assert.strictEqual(sched('har subah 9 baje'), 'daily morning 9');
assert.strictEqual(sched('har shaam 6 baje'), 'daily evening 6');
assert.strictEqual(sched('do din baad'), 'in do day');
assert.strictEqual(sched('ek hafte baad'), 'in ek week');
assert.strictEqual(sched('ek mahine baad'), 'in ek month');
assert.strictEqual(sched('agle hafte somvaar subah 9 baje'),
  'next monday morning 9');
assert.strictEqual(sched('is somvaar subah 9 baje'),
  'this monday morning 9');

row('karo-command miss tax', () => command('scroll down'),
    () => command('scroll down karo'), 20000);
console.log('cont35 ok');
