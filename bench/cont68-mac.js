// Cont68 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Restarted ASR (open um open chrome, scroll down scroll down,
// open chrome no wait open youtube, hey sky um glide) missed
// everywhere; dedupe only collapsed consecutive doubles.
// Restarted variants run on a miss only, matched search untouched.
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
function deduped(text) {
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
  for (const marker of [['no', 'wait'], ['wait', 'no'],
      ['arre', 'nahi'], ['nahi', 'nahi'], ['sorry'], ['oops']])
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
  return tries;
}
assert.ok(deduped('open um open chrome').includes('open chrome'));
assert.ok(deduped('scroll down scroll down')
  .includes('scroll down'));
assert.ok(deduped('open chrome no wait open youtube')
  .includes('open youtube'));
assert.ok(deduped('sorry open youtube').includes('open youtube'));
assert.deepStrictEqual(deduped('open chrome'), []);
const COMMANDS = { 'scroll down': 'down', 'stop': 'stop' };
const SITES = { youtube: 'https://www.youtube.com',
  argocd: 'https://argoproj.github.io/cd/' };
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
assert.strictEqual(intent('open um open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('scroll please scroll down'), 'down');
assert.strictEqual(intent('scroll down scroll down'), 'down');
assert.strictEqual(intent('youtube kholo youtube kholo'),
  'https://www.youtube.com');
assert.strictEqual(intent('open argocd no wait open youtube'),
  'https://www.youtube.com');
assert.strictEqual(intent('sorry open argocd'),
  'https://argoproj.github.io/cd/');
assert.strictEqual(intent('search no wait ha ha'),
  'search:no wait ha ha');
assert.strictEqual(intent('open argocd'),
  'https://argoproj.github.io/cd/');
const GREET = new Set(['hey']);
const LIKE = new Set(['skyglide']);
function wake(text) {
  const raw = text.split(' '), words = [], match = [];
  for (let i = 0; i < raw.length; i++) {
    if (raw[i] === 'sky' && FILLERS.has(raw[i + 1]) &&
        ['glide', 'glade'].includes(raw[i + 2])) {
      words.push('skyglide'); match.push('skyglide'); i += 2;
    } else if (raw[i] === 'sky' &&
        ['glide', 'glade'].includes(raw[i + 1])) {
      words.push('skyglide'); match.push('skyglide'); i++;
    } else { words.push(raw[i]); match.push(raw[i]); }
  }
  const i = match.findIndex((x) => LIKE.has(x));
  if (i < 0 || !(i === 0 || GREET.has(match[i - 1]))) return null;
  return words.slice(i + 1);
}
assert.deepStrictEqual(wake('hey sky um glide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('sky please glide open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky um glide is on'), null);
row('exact-open hit (no dedupe paid)',
  () => intent('open argocd'), () => intent('open argocd'), 20000);
row('open-um-open restarted miss',
  () => intent('open argocd'),
  () => intent('open um open youtube'), 20000);
row('scroll-down twice miss',
  () => intent('scroll down'),
  () => intent('scroll down scroll down'), 20000);
row('no-wait correction miss',
  () => intent('open youtube'),
  () => intent('open argocd no wait open youtube'), 20000);
row('wake sky um glide',
  () => wake('hey skyglide open chrome'),
  () => wake('hey sky um glide open chrome'), 20000);
console.log('cont68 ok');
