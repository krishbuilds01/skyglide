// Cont71 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Chained restarts (scroll down x3, open open chrome open) missed:
// deduped variants were never re-deduped. Strike-that/never-mind/
// galat corrections and framework sites missed too. Miss only.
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
const FILLERS = new Set(['um', 'uh', 'erm', 'hmm', 'please',
  'matlab', 'actually', 'basically', 'yaar', 'zara', 'toh', 'na',
  'ji']);
function deduped(text, depth = 0) {
  const words = text.split(' ');
  if (words.length < 2) return [];
  const collapsed = words.filter((w, i) => words[i - 1] !== w);
  const unstuttered = collapsed.filter((w, i) =>
    !(collapsed[i + 1] && collapsed[i + 1] !== w &&
      collapsed[i + 1].startsWith(w)));
  const restarted = [];
  for (let index = 0; index < words.length; index++) {
    let next = index + 1;
    while (next < words.length && FILLERS.has(words[next]) &&
           next - index <= 2) next++;
    if (next > index + 1 && next < words.length &&
        words[next] === words[index])
      restarted.push([...words.slice(0, index),
        ...words.slice(next)].join(' '));
  }
  if (words.length >= 4 && words.length % 2 === 0) {
    const half = words.length / 2;
    if (words.slice(0, half).join(' ') ===
        words.slice(half).join(' '))
      restarted.push(words.slice(0, half).join(' '));
  }
  // Cut-off restart: first try is a prefix of the restart.
  if (words.length >= 4) {
    for (let split = 2; split < words.length; split++) {
      if (split > words.length - split + 2) continue;
      const first = words.slice(0, split);
      const again = words.slice(split);
      const pairs = first.slice(0, again.length)
        .map((w, i) => [w, again[i]]);
      if (first[0] === again[0] &&
          pairs.every(([a, b]) => b.startsWith(a)) &&
          pairs.some(([a, b]) => a !== b))
        restarted.push(again.join(' '));
    }
  }
  // Trailing echo: phrase, then its own start again, cut off.
  for (let split = 1; split < words.length; split++) {
    const suffix = words.slice(split);
    if (suffix.length > split) continue;
    if (split === 1 && suffix[0] === words[0]) continue;
    if (suffix.every((w, i) => words[i].startsWith(w)) &&
        (suffix[0] === words[0] || suffix[0].length >= 2))
      restarted.push(words.slice(0, split).join(' '));
  }
  for (const marker of [['strike', 'that'], ['cancel', 'that'],
      ['never', 'mind'], ['nevermind'], ['meri', 'galti'],
      ['galat'], ['nope'], ['nah'], ['arre', 'yaar'],
      ['scratch', 'that'], ['forget', 'that'],
      ['forget', 'it'], ['bhool', 'jao'], ['bhool', 'ja'],
      ['chhod', 'do'], ['chhodo'], ['rehne', 'do'],
      ['galti', 'se'], ['no', 'no'], ['nahi'], ['i', 'said'],
      ['no', 'wait'], ['wait', 'no'],
      ['arre', 'nahi'], ['nahi', 'nahi'], ['sorry'], ['oops'],
      ['i', 'mean'], ['i', 'meant'], ['mera', 'matlab'],
      ['matlab'], ['actually'], ['wait'], ['hold', 'on'],
      ['ek', 'minute'], ['one', 'sec'], ['one', 'second'],
      ['ek', 'second']])
    for (let index = 0; index < words.length; index++)
      if (index + marker.length < words.length &&
          words.slice(index, index + marker.length).join(' ') ===
            marker.join(' '))
        restarted.push(words.slice(index + marker.length)
          .join(' '));
  const tries = [];
  for (const v of [collapsed.join(' '), unstuttered.join(' '),
                   ...restarted]) {
    if (v !== text && v && !tries.includes(v)) {
      tries.push(v);
      for (const sv of squeezed(v))
        if (!tries.includes(sv)) tries.push(sv);
    }
  }
  // Chained restarts: one more level per variant, capped.
  if (depth < 2)
    for (const v of [...tries]) {
      if (tries.length >= 96) break;
      for (const again of deduped(v, depth + 1))
        if (!tries.includes(again)) tries.push(again);
    }
  return tries;
}
assert.ok(deduped('scroll down scroll down scroll down')
  .includes('scroll down'));
assert.ok(deduped('open open chrome open').includes('open chrome'));
assert.ok(deduped('open chrome open open').includes('open chrome'));
assert.ok(deduped('open chr open chrome open')
  .includes('open chrome'));
assert.ok(deduped('youtube youtube kholo youtube')
  .includes('youtube kholo'));
assert.ok(!deduped('open chrome open youtube')
  .includes('open chrome'));
assert.deepStrictEqual(deduped('open chrome'), []);
const COMMANDS = { 'scroll down': 'down', 'stop': 'stop' };
const SITES = { youtube: 'https://www.youtube.com',
  react: 'https://react.dev', nextjs: 'https://nextjs.org',
  tailwind: 'https://tailwindcss.com',
  prisma: 'https://www.prisma.io' };
function intentOnce(s) {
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
assert.strictEqual(intent('scroll down scroll down scroll down'),
  'down');
assert.strictEqual(intent('open open youtube open'),
  'https://www.youtube.com');
assert.strictEqual(intent('open react strike that open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('open chrome never mind open nextjs'),
  'https://nextjs.org');
assert.strictEqual(intent('galat open tailwind'),
  'https://tailwindcss.com');
assert.strictEqual(intent('meri galti open prisma'),
  'https://www.prisma.io');
assert.strictEqual(intent('nope open react'), 'https://react.dev');
assert.strictEqual(intent('search galat ha ha'),
  'search:galat ha ha');
assert.strictEqual(intent('open react'), 'https://react.dev');
const GREET = new Set(['hey']);
const LIKE = new Set(['skyglide', 'skyglid']);
const CUT = new Set(['sky', 'skye', 'skai', 'skyg', 'skygl',
  'skygli', 'skyglid']);
function wake(text) {
  const raw = text.split(' '), words = [], match = [];
  for (let i = 0; i < raw.length; i++) {
    if (CUT.has(raw[i]) && LIKE.has(raw[i + 1])) {
      words.push('skyglide'); match.push('skyglide'); i++;
    } else if (raw[i] === 'sky' &&
        ['gli', 'glid', 'gly', 'gla'].includes(raw[i + 1]) &&
        ['glide', 'glade'].includes(raw[i + 2])) {
      words.push('skyglide'); match.push('skyglide'); i += 2;
    } else if (raw[i] === 'sky' &&
        ['glide', 'glade'].includes(raw[i + 1])) {
      words.push('skyglide'); match.push('skyglide'); i++;
    } else { words.push(raw[i]); match.push(raw[i]); }
  }
  const i = match.findIndex((x) => LIKE.has(x));
  if (i < 0 || !(i === 0 || GREET.has(match[i - 1]))) return null;
  let start = i + 1;
  while (start < words.length &&
         (LIKE.has(match[start]) || GREET.has(match[start]) ||
          CUT.has(match[start]) ||
          ['glide', 'glade', 'gli', 'glid'].includes(match[start])))
    start++;
  return words.slice(start);
}
assert.deepStrictEqual(
  wake('hey skyglide skyglide sky open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey hey skyglide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the skyglide sky is on'), null);
row('exact-open hit (no dedupe paid)',
  () => intent('open react'), () => intent('open react'), 20000);
row('scroll-down x3 chained miss',
  () => intent('scroll down'),
  () => intent('scroll down scroll down scroll down'), 20000);
row('open-open-youtube-open chained miss',
  () => intent('open youtube'),
  () => intent('open open youtube open'), 20000);
row('strike-that correction miss',
  () => intent('open youtube'),
  () => intent('open react strike that open youtube'), 20000);
row('wake skyglide skyglide sky echo',
  () => wake('hey skyglide open chrome'),
  () => wake('hey skyglide skyglide sky open chrome'), 20000);
console.log('cont71 ok');
