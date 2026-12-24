// Cont34 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Ko-kholo/open-karo, oblique tab ordinals, search-kar-do, click
// kar-do, ruk-jaao stop, suno-na wake, har-hafte/ko-daypart/mahine-ki
// schedules and monthly-first-monday were all missed: each miss cost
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

const SITES = { youtube: 'https://www.youtube.com' };
const APPS = new Set(['chrome']);
function openTarget(seg) {
  for (const s of [' khol do', ' kholo', ' khol', ' open kar do',
                   ' open karo', ' launch karo'])
    if (seg.endsWith(s)) return openTarget('open ' + seg.slice(0, -s.length));
  for (const p of ['kholo ', 'khol do ', 'khol ', 'open karo ',
                   'launch karo ', 'start karo '])
    if (seg.startsWith(p)) return openTarget('open ' + seg.slice(p.length));
  if (!seg.startsWith('open ')) return null;
  let target = seg.slice(5);
  if (target.startsWith('the ')) target = target.slice(4);
  if (target.endsWith(' ko')) target = target.slice(0, -3);
  if (SITES[target]) return ['browser_open', SITES[target]];
  if (APPS.has(target)) return ['open_app', target];
  return null;
}
assert.deepStrictEqual(openTarget('youtube ko kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(openTarget('chrome ko khol do'), ['open_app', 'chrome']);
assert.deepStrictEqual(openTarget('open karo youtube'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(openTarget('youtube open karo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(openTarget('open unknownthing'), null);

const ORDINAL = { dusra: 2, teesra: 3, pehle: 1, dusre: 2, doosre: 2,
  teesre: 3, tisre: 3, chauthhe: 4, paanchve: 5, panchve: 5,
  chhathe: 6, saatve: 7, aathve: 8, nauve: 9 };
function tab(segIn) {
  let seg = segIn;
  for (const s of [' khol do', ' kholo', ' khol'])
    if (seg.endsWith(s)) { seg = seg.slice(0, -s.length); break; }
  const w = seg.split(' ');
  if (w.length === 2 && w[1] === 'tab' && ORDINAL[w[0]])
    return 'cmd+' + ORDINAL[w[0]];
  return null;
}
assert.strictEqual(tab('dusre tab kholo'), 'cmd+2');
assert.strictEqual(tab('teesre tab'), 'cmd+3');

function searchKarDo(seg) {
  for (const p of ['search kar do ', 'search karo '])
    if (seg.startsWith(p)) return seg.slice(p.length) || null;
  for (const s of [' search kar do', ' search karo'])
    if (seg.endsWith(s)) return seg.slice(0, -s.length) || null;
  return null;
}
assert.strictEqual(searchKarDo('cats search kar do'), 'cats');
assert.strictEqual(searchKarDo('search kar do cats'), 'cats');

function clickLabel(seg) {
  for (const s of [' pe click kar do', ' par click kar do',
                   ' pe click karo', ' click kar do', ' click karo',
                   ' dabao'])
    if (seg.endsWith(s)) {
      let label = seg.slice(0, -s.length);
      for (const t of [' pe', ' par', ' ko'])
        if (label.endsWith(t)) label = label.slice(0, -t.length);
      return label;
    }
  return null;
}
assert.strictEqual(clickLabel('settings pe click kar do'), 'settings');

const STOP = new Set(['stop', 'ruk jao', 'ruk jaao', 'band kar do',
  'stop kar do', 'cancel kar do', 'bas kar do', 'ruk jao na',
  'stop na', 'band karo na']);
assert.ok(STOP.has('ruk jaao') && STOP.has('band kar do'));

const GREET = new Set(['hey', 'suno', 'namaskar']);
const FILLER = new Set(['na', 'toh', 'yaar', 'ji']);
const SOUNDS = new Set(['skyglide', 'skyglider', 'skyglidee']);
function wake(text) {
  const w = text.split(' ');
  for (let i = 0; i < w.length; i++) {
    if (!SOUNDS.has(w[i])) continue;
    if (i === 0 || GREET.has(w[i - 1])) return w.slice(i + 1);
    if (i > 1 && FILLER.has(w[i - 1]) && GREET.has(w[i - 2]))
      return w.slice(i + 1);
  }
  return null;
}
assert.deepStrictEqual(wake('suno na skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey yaar skyglide'), []);
assert.deepStrictEqual(wake('namaskar skyglider open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('suno na friend skyglide'), null);

// Schedule mapping mirror: hinglish words -> canonical shape.
const DAY = { somvaar: 'monday' };
const WORDNUM = { sattar: '70', assi: '80', nabbe: '90', sau: '100' };
function sched(text) {
  const parts = text.split(' ').filter(p => p !== 'baje');
  const mapped = [];
  for (let i = 0; i < parts.length; i++) {
    const p = parts[i];
    if (p === 'har' && ['hafte', 'hafta'].includes(parts[i + 1])
        && DAY[parts[i + 2]]) {
      mapped.push('weekly', DAY[parts[i + 2]]); i += 2;
    } else if (p === 'ko' && ['morning', 'afternoon', 'evening',
               'night', 'tomorrow', 'tonight', 'parso']
               .includes(mapped.at(-1))) {
      // grammar
    } else if (p === 'mahine' || p === 'mahina') mapped.push('monthly');
    else if (p === 'ki' && mapped.at(-1) === 'monthly') { /* grammar */ }
    else if (p === 'tareekh' && /^\d+$/.test(mapped.at(-1) || ''))
      mapped[mapped.length - 1] += 'st';
    else if (p === 'kal') mapped.push('tomorrow');
    else if (p === 'shaam') mapped.push('evening');
    else if (p === 'subah') mapped.push('morning');
    else if (p === 'baad') mapped.unshift('in');
    else mapped.push(WORDNUM[p] ?? DAY[p] ?? p);
  }
  return mapped.join(' ');
}
assert.strictEqual(sched('har hafte somvaar subah 9 baje'),
  'weekly monday morning 9');
assert.strictEqual(sched('kal shaam ko 6 baje'), 'tomorrow evening 6');
assert.strictEqual(sched('mahine ki 1 tareekh 9am'), 'monthly 1st 9am');
assert.strictEqual(sched('sattar minute baad'), 'in 70 minute');
assert.strictEqual(sched('sau minute baad'), 'in 100 minute');

// Monthly first monday: nth+day shape must not bail as bad monthly.
function monthlyShape(parts) {
  let rest = parts.slice();
  if (rest[0] === 'monthly') rest = rest.slice(1);
  else if (rest[0] === 'every' && rest[1] === 'month') rest = rest.slice(2);
  const nthDay = ['first', 'second', 'third', 'fourth', 'fifth', 'last']
      .includes(rest[0])
    && ['monday', 'tuesday', 'wednesday', 'thursday', 'friday',
        'saturday', 'sunday'].includes(rest[1]);
  if (nthDay) return 'monthlyDay';
  if (/^\d+(st|nd|rd|th)$/.test(rest[0] || '')) return 'monthly';
  return null;
}
assert.strictEqual(monthlyShape(['monthly', 'first', 'monday', '9am']),
  'monthlyDay');
assert.strictEqual(monthlyShape(['every', 'month', 'first', 'monday', '9am']),
  'monthlyDay');
assert.strictEqual(monthlyShape(['monthly', '1st', '9am']), 'monthly');

row('ko-kholo miss tax', () => openTarget('open youtube'),
    () => openTarget('youtube ko kholo'), 20000);
console.log('cont34 ok');
