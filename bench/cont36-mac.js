// Cont36 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Na-after-verb, kar-not-karo, snapchat/threads targets, bada/tab-
// change commands, sun/bro wake and har-count schedules were all
// missed: each miss cost a model round trip (or the wake call).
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

const SITES = { youtube: 'https://www.youtube.com',
  snapchat: 'https://www.snapchat.com',
  threads: 'https://www.threads.net' };
const PHRASES = { 'youtube music': 'https://music.youtube.com',
  'google mail': 'https://mail.google.com' };
function openTarget(seg) {
  for (const p of ['kholo na ', 'open karo na ', 'kholo ', 'open '])
    if (seg.startsWith(p)) {
      const t = seg.slice(p.length);
      if (PHRASES[t]) return ['browser_open', PHRASES[t]];
      if (SITES[t]) return ['browser_open', SITES[t]];
      return null;
    }
  for (const p of ['search karo na ', 'play karo na '])
    if (seg.startsWith(p)) return ['search', seg.slice(p.length)];
  return null;
}
assert.deepStrictEqual(openTarget('kholo na youtube'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(openTarget('open snapchat'),
  ['browser_open', 'https://www.snapchat.com']);
assert.deepStrictEqual(openTarget('open youtube music'),
  ['browser_open', 'https://music.youtube.com']);
assert.deepStrictEqual(openTarget('search karo na cats'),
  ['search', 'cats']);
assert.strictEqual(openTarget('open unknownthing'), null);

const COMMANDS = { 'volume kam karo': 'volume_down',
  'mute karo': 'mute', 'bada karo': 'cmd+=',
  'tab change karo': 'ctrl+tab', 'tab khol': 'cmd+t' };
function command(seg) {
  if (COMMANDS[seg]) return COMMANDS[seg];
  if (seg.endsWith(' kar') && COMMANDS[seg + 'o'])
    return COMMANDS[seg + 'o'];
  return null;
}
assert.strictEqual(command('volume kam kar'), 'volume_down');
assert.strictEqual(command('mute kar'), 'mute');
assert.strictEqual(command('bada karo'), 'cmd+=');
assert.strictEqual(command('window band kar'), null);

const GREET = new Set(['hey', 'sun', 'bro', 'dost']);
const FILL = new Set(['dost', 'bro', 'bhai']);
const SOUNDS = new Set(['skyglide', 'skyglade', 'skiglide']);
function wake(text) {
  const w = text.split(' ');
  for (let i = 0; i < w.length; i++)
    if (SOUNDS.has(w[i]) && (i === 0 || GREET.has(w[i - 1])
        || (i > 1 && FILL.has(w[i - 1]) && GREET.has(w[i - 2]))))
      return w.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('sun skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey bro skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey skyglade open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglade is fun'), null);

// Schedule mapping mirror: hinglish words -> canonical shape.
const NUM = { do: '2' };
function sched(text) {
  const parts = text.split(' ').filter(p => p !== 'baje');
  const mapped = [];
  for (let i = 0; i < parts.length; i++) {
    const p = parts[i];
    if (p === 'har' && (NUM[parts[i + 1]] || /^\d+$/.test(parts[i + 1] || ''))
        && ['ghante', 'din', 'hafte'].includes(parts[i + 2])) {
      mapped.push('every', parts[i + 1],
        { ghante: 'hours', din: 'days', hafte: 'weeks' }[parts[i + 2]]);
      i += 2;
    } else if (p === 'har' && parts[i + 1] === 'weekend') {
      mapped.push('weekends'); i += 1;
    } else if (p === 'har' && parts[i + 1] === 'rozana') {
      mapped.push('daily'); i += 1;
    } else if ((p === 'agle' || p === 'agli')
        && (parts[i + 1] === 'din' || parts[i + 1] === 'subah')) {
      mapped.push('tomorrow');
      if (parts[i + 1] === 'din') i += 1;
    } else if (p === 'roz') mapped.push('daily');
    else mapped.push(p === 'subah' ? 'morning' : p);
  }
  if (mapped.length >= 3 && mapped.at(-1) === 'daily')
    return ['daily', ...mapped.slice(0, -1)].join(' ');
  return mapped.join(' ');
}
assert.strictEqual(sched('har do ghante'), 'every do hours');
assert.strictEqual(sched('har do din subah 9 baje'),
  'every do days morning 9');
assert.strictEqual(sched('har weekend subah 10 baje'),
  'weekends morning 10');
assert.strictEqual(sched('agle din subah 9 baje'),
  'tomorrow morning 9');
assert.strictEqual(sched('subah 9 baje roz'), 'daily morning 9');

row('na-verb miss tax', () => openTarget('open youtube'),
    () => openTarget('kholo na youtube'), 20000);
console.log('cont36 ok');
