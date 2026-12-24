// Cont67 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Stuttered ASR (open open chrome, har har somvaar, sky sky glide)
// missed everywhere; squeeze only fixes letter runs. Dedupe-on-miss
// collapses doubled words, drops prefix-stutter (op open), and
// um/uh/matlab fillers strip up front.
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
function deduped(text) {
  const words = text.split(' ');
  if (words.length < 2) return [];
  const collapsed = words.filter((w, i) => words[i - 1] !== w);
  const unstuttered = collapsed.filter((w, i) =>
    !(collapsed[i + 1] && collapsed[i + 1] !== w &&
      collapsed[i + 1].startsWith(w)));
  const tries = [];
  for (const v of [collapsed.join(' '), unstuttered.join(' ')]) {
    if (v !== text && v && !tries.includes(v)) {
      tries.push(v);
      for (const sv of squeezed(v))
        if (!tries.includes(sv)) tries.push(sv);
    }
  }
  return tries;
}
assert.strictEqual(deduped('open open chrome')[0], 'open chrome');
assert.strictEqual(deduped('op open chrome')[0], 'open chrome');
assert.strictEqual(deduped('har har somvaar subah 9 baje')[0],
  'har somvaar subah 9 baje');
assert.deepStrictEqual(deduped('open chrome'), []);
assert.deepStrictEqual(deduped('search ha ha').length > 0, true);
const COMMANDS = { 'scroll down': 'down', 'stop': 'stop' };
const SITES = { youtube: 'https://www.youtube.com',
  circleci: 'https://circleci.com' };
function intentOnce(s) {
  for (const p of ['um ', 'uh ', 'hmm ', 'matlab ', 'actually '])
    if (s.startsWith(p)) s = s.slice(p.length);
  if (COMMANDS[s]) return COMMANDS[s];
  if (s.startsWith('search ')) return 'search:' + s.slice(7);
  if (s.startsWith('open ')) return SITES[s.slice(5)] || null;
  if (s.endsWith(' kholo')) return SITES[s.slice(0, -6)] || null;
  return null;
}
function intent(s) {
  return intentOnce(s) ||
    [...deduped(s), ...squeezed(s)].map(intentOnce).find(Boolean) ||
    null;
}
assert.strictEqual(intent('open open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('youtube youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('scroll scroll down'), 'down');
assert.strictEqual(intent('op open circleci'),
  'https://circleci.com');
assert.strictEqual(intent('um youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('matlab scroll down'), 'down');
assert.strictEqual(intent('search ha ha'), 'search:ha ha');
assert.strictEqual(intent('stop stop'), 'stop');
const GREET = new Set(['hey']);
const FILL = new Set(['um', 'uh', 'yaar']);
const LIKE = new Set(['skyglide', 'skygladdii']);
function wake(text) {
  const raw = text.split(' '), words = [], match = [];
  for (let i = 0; i < raw.length; i++) {
    if (raw[i] === 'sky' && raw[i + 1] === 'sky' &&
        ['glide', 'glade'].includes(raw[i + 2])) {
      words.push('skyglide'); match.push('skyglide'); i += 2;
    } else if (raw[i] === 'sky' &&
        ['glide', 'glade'].includes(raw[i + 1])) {
      words.push('skyglide'); match.push('skyglide'); i++;
    } else { words.push(raw[i]); match.push(raw[i]); }
  }
  const i = match.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  const ok = i === 0 || GREET.has(match[i - 1]) ||
    (i > 1 && FILL.has(match[i - 1]) && GREET.has(match[i - 2])) ||
    (i > 3 && FILL.has(match[i - 1]) && FILL.has(match[i - 2]) &&
     FILL.has(match[i - 3]) && GREET.has(match[i - 4]));
  if (!ok) return null;
  let start = i + 1;
  while (start < words.length &&
         (LIKE.has(match[start]) || GREET.has(match[start]) ||
          ['glide', 'glade'].includes(match[start]))) start++;
  return words.slice(start);
}
assert.deepStrictEqual(wake('hey sky sky glide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('sky sky glide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey um um um skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glide glide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky sky glide is on'), null);
row('exact-open hit (no dedupe paid)',
  () => intent('open circleci'), () => intent('open circleci'), 20000);
row('open-open stuttered miss',
  () => intent('open circleci'),
  () => intent('open open youtube'), 20000);
row('scroll-scroll stuttered miss',
  () => intent('scroll down'),
  () => intent('scroll scroll down'), 20000);
row('wake sky sky glide',
  () => wake('hey skyglide open chrome'),
  () => wake('hey sky sky glide open chrome'), 20000);
console.log('cont67 ok');
