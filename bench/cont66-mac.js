// Cont66 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Elongation lists missed the next length every batch
// (chaachijiiiii, dabaa dijiyegaaa, har somwaaraaaaa,
// skygladdiiiiiiiiii). Squeeze-on-miss covers any length.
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
function squeeze(text, mode) {
  let out = '';
  for (let i = 0; i < text.length;) {
    let end = i;
    while (end < text.length && text[end] === text[i]) end++;
    const run = end - i;
    const keep = mode === 'smart'
      ? ('aeioulsfz'.includes(text[i]) ? 2 : 1) : mode;
    out += text[i].repeat(run < 3 ? run : keep);
    i = end;
  }
  return out;
}
function squeezed(text) {
  const tries = [];
  for (const v of [squeeze(text, 'smart'), squeeze(text, 2),
                   squeeze(text, 1)])
    if (v !== text && !tries.includes(v)) tries.push(v);
  return tries;
}
assert.strictEqual(squeezed('scrolll downnn')[0], 'scroll down');
assert.strictEqual(squeezed('chaachijiiiii youtube kholo')[0],
  'chaachijii youtube kholo');
assert.strictEqual(squeezed('home dabaa dijiyegaaa')[0],
  'home dabaa dijiyegaa');
assert.strictEqual(squeezed('har somwaaraaaaa subah 9 baje')[0],
  'har somwaaraa subah 9 baje');
assert.strictEqual(squeezed('skygladdiiiiiiiiii')[0], 'skygladdii');
assert.deepStrictEqual(squeezed('open chrome'), []);
assert.ok(squeezed('stooop').includes('stop'));
const COMMANDS = { 'scroll down': 'down',
  'home dabaa dijiyegaa': 'home' };
const SITES = { youtube: 'https://www.youtube.com',
  loggly: 'https://www.loggly.com' };
function intentOnce(s) {
  for (const p of ['chaachijii ', 'maamijii '])
    if (s.startsWith(p)) s = s.slice(p.length);
  if (COMMANDS[s]) return COMMANDS[s];
  if (s.startsWith('open ')) return SITES[s.slice(5)] || null;
  if (s.endsWith(' kholo')) return SITES[s.slice(0, -6)] || null;
  return null;
}
function intent(s) {
  return intentOnce(s) ||
    squeezed(s).map(intentOnce).find(Boolean) || null;
}
assert.strictEqual(intent('chaachijiiiii youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('scrolll downnn'), 'down');
assert.strictEqual(intent('home dabaa dijiyegaaa'), 'home');
assert.strictEqual(intent('open loggly'), 'https://www.loggly.com');
assert.strictEqual(intent('open chrome'), null); // not a site here
const GREET = new Set(['hey', 'chaachijii']);
const LIKE = new Set(['skyglide', 'skygladdii']);
function wake(text) {
  const raw = text.split(' '), words = [], match = [];
  for (let i = 0; i < raw.length; i++) {
    if (raw[i] === 'sky' &&
        squeeze(raw[i + 1] || '', 'smart') === 'gladdii') {
      words.push('skyglide'); match.push('skyglide'); i++;
    } else {
      words.push(raw[i]); match.push(squeeze(raw[i], 'smart'));
    }
  }
  const i = match.findIndex((x) => LIKE.has(x));
  if (i < 0 || !(i === 0 || GREET.has(match[i - 1]))) return null;
  return words.slice(i + 1);
}
assert.deepStrictEqual(wake('chaachijiiiii skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey skygladdiiiiiiiiii open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky gladdiiiiiiiiii open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky gladdiiiiiiiiii is on'), null);
assert.deepStrictEqual(wake('hey skyglide play loooove'),
  ['play', 'loooove']); // returned as heard, not squeezed
row('exact-open hit (no squeeze paid)',
  () => intent('open loggly'), () => intent('open loggly'), 20000);
row('chaachijiiiii-open squeezed miss',
  () => intent('open loggly'),
  () => intent('chaachijiiiii youtube kholo'), 20000);
row('scrolll-downnn squeezed miss',
  () => intent('scroll down'), () => intent('scrolll downnn'), 20000);
row('wake skygladdiiiiiiiiii',
  () => wake('hey skyglide open chrome'),
  () => wake('hey skygladdiiiiiiiiii open chrome'), 20000);
console.log('cont66 ok');
