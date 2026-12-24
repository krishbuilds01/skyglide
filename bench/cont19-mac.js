// Cont19 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) local tools normalise-all-then-keep-20 vs prefix-first.
// 2) dangerous label space-split (misses pay-now) vs punct-split.
// 3) wake sky+glide only vs sky+glides/glyde join + greetings.
// 4) tool-result head prefixes old vs +returned-failure prefixes.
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

// 1) looping model returns 5000 tools; batch cap is 20
const many = Array.from({ length: 5000 }, () => ({ name: ' Click ', args: { x: 1 } }));
const norm = t => ({ name: t.name.trim().toLowerCase(), args: t.args });
const toolsOld = () => many.map(norm).slice(0, 20).length;
const toolsNew = () => many.slice(0, 64).map(norm).slice(0, 20).length;
assert.equal(toolsOld(), toolsNew());
row('local 5000 tools', toolsOld, toolsNew, 2000);

// 2) dangerous words with punctuation stuck on
const danger = new Set(['send', 'pay', 'delete', 'buy']);
const oldDanger = label => label.toLowerCase().split(' ').some(w => danger.has(w));
const newDanger = label => label.toLowerCase().split(/[^a-z0-9]+/).some(w => danger.has(w));
for (const l of ['Pay-now', 'Send!', '(Delete)', 'pay now'])
  assert.equal(oldDanger(l), l === 'pay now', l), assert.equal(newDanger(l), true, l);
assert.equal(newDanger('Sender'), false);
row('dangerous label', () => oldDanger('Pay-now'), () => newDanger('Pay-now'), 200000);

// 3) wake name split / greeting variants
const greetOld = new Set(['hey', 'hi', 'hello', 'ok', 'please']);
const greetNew = new Set([...greetOld, 'heyy', 'hii', 'yo', 'namaste', 'um', 'uh']);
function wake(text, greet, join) {
  const raw = text.toLowerCase().split(/[^a-z0-9]+/).filter(Boolean);
  const words = [];
  for (let i = 0; i < raw.length; i++) {
    if (raw[i] === 'sky' && join.includes(raw[i + 1])) { words.push('skyglide'); i++; }
    else words.push(raw[i]);
  }
  return words.some((w, i) => w === 'skyglide' && (i === 0 || greet.has(words[i - 1])));
}
for (const t of ['hey sky glides open youtube', 'namaste skyglide gaana chalao', 'um skyglide scroll down']) {
  assert.equal(wake(t, greetOld, ['glide']), false, t);
  assert.equal(wake(t, greetNew, ['glide', 'glides', 'glyde', 'glydes']), true, t);
}
assert.equal(wake('i read about skyglide', greetNew, ['glide']), false);
row('wake variants', () => wake('hey sky glides open youtube', greetOld, ['glide']),
  () => wake('hey sky glides open youtube', greetNew, ['glide', 'glides', 'glyde', 'glydes']), 100000);

// 4) returned failures the batch ran past
const oldPrefixes = ['error:', 'failed:', 'not found', 'ambiguous', 'cannot read'];
const newPrefixes = [...oldPrefixes, 'clipboard has no', 'nothing to undo',
  'nothing undoable', 'cannot ', 'unable to', 'no app called'];
const failed = (s, ps) => {
  const head = s.trimStart().slice(0, 32).toLowerCase();
  if (head.startsWith('mark ') && head.includes('stale')) return true;
  return ps.some(p => head.startsWith(p));
};
for (const s of ['Mark 3 is stale or unknown in Chrome.', 'Clipboard has no text', 'Nothing to undo yet']) {
  assert.equal(oldPrefixes.some(p => s.toLowerCase().startsWith(p)), false, s);
  assert.equal(failed(s, newPrefixes), true, s);
}
assert.equal(failed('Clicked mark 3', newPrefixes), false);
row('tool result head', () => failed('Clicked Send', oldPrefixes),
  () => failed('Clicked Send', newPrefixes), 200000);
console.log('cont19 bench ok');
