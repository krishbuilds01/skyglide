// Cont27 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) AX makeLabel: cap+trim copies of a 20k title vs one lazy pass to 80.
// 2) Settings.choice: cap-before-trim bug row (accuracy).
// 3) AX contains: verbatim scan of a 180k doc vs head+tail cap.
//    JS slices copy (row loses); Swift prefix/suffix are substrings
//    sharing storage, so the cap there is bounded work, not a copy.
// 4) SnapshotDiff bucket: scan past exact match vs break on distance 0.
// 5) ScreenElement.line: map a 10k label whole vs cap at 120 first.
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

// makeLabel old: prefix(1000) copy, trim copy, flatten; a title that is
// 1000 spaces then "Save" reads as no label at all.
function labelOld(text) {
  const t = text.slice(0, 1000).trim();
  if (!t) return null;
  let out = '', space = true;
  for (const ch of t.slice(0, 1000)) {
    if (/\s/.test(ch)) { if (!space) { out += ' '; space = true; } }
    else { out += ch; space = false; if (out.length >= 80) break; }
  }
  return out.replace(/ $/, '');
}
function labelNew(text) {
  let out = '', space = true, scanned = 0;
  for (const ch of text) {
    if (++scanned > 100000 && !out) break; // whitespace flood cap
    if (/\s/.test(ch)) { if (!space) { out += ' '; space = true; } }
    else { out += ch; space = false; if (out.length >= 80) break; }
  }
  const done = out.replace(/ $/, '');
  return done || null;
}
assert.strictEqual(labelOld(' '.repeat(1000) + 'Save'), null); // the bug
assert.strictEqual(labelNew(' '.repeat(1000) + 'Save'), 'Save');
assert.strictEqual(labelNew('  Save   now\nplease '), 'Save now please');
assert.strictEqual(labelOld('  Save   now\nplease '), 'Save now please');
const longTitle = 'Save ' + 'word '.repeat(4000);
assert.strictEqual(labelOld(longTitle), labelNew(longTitle));
row('makeLabel 20k title', () => labelOld(longTitle), () => labelNew(longTitle), 20000);

// choice old: prefix(64) then trim; 64 spaces + "fast" resets to default.
const choiceOld = raw => raw.slice(0, 64).trim().toLowerCase();
const choiceNew = raw => raw.replace(/^\s+/, '').slice(0, 64).trim().toLowerCase();
assert.strictEqual(choiceOld(' '.repeat(64) + 'fast'), ''); // the bug
assert.strictEqual(choiceNew(' '.repeat(64) + 'fast'), 'fast');
row('choice leading spaces (accuracy)', () => choiceOld(' '.repeat(64) + 'fast'),
  () => choiceNew(' '.repeat(64) + 'fast'), 20000);

// contains old: verbatim range over the whole document, and a
// whitespace-only needle "verifies" against any field with a space.
const doc = 'lorem ipsum '.repeat(15000); // 180k
assert.strictEqual(doc.includes(' '), true); // whitespace verify bug
row('contains miss 180k doc', () => doc.includes('zebra crossing'),
  () => (doc.slice(0, 32768) + doc.slice(-32768)).includes('zebra crossing'), 2000);

// SnapshotDiff: 40 same-label old entries, exact match first.
const bucket = Array.from({ length: 40 }, (_, i) => ({ x: 100 + i * 20, y: 100 }));
function diffOld() {
  let best = -1, bestD = Infinity;
  bucket.forEach((c, i) => {
    const d = Math.abs(c.x - 100) + Math.abs(c.y - 100);
    if (d < bestD) { bestD = d; best = i; }
  });
  return best;
}
function diffNew() {
  let best = -1, bestD = Infinity;
  for (let i = 0; i < bucket.length; i++) {
    const d = Math.abs(bucket[i].x - 100) + Math.abs(bucket[i].y - 100);
    if (d < bestD) { bestD = d; best = i; if (d === 0) break; }
  }
  return best;
}
assert.strictEqual(diffOld(), diffNew());
row('diff bucket exact-first', diffOld, diffNew, 50000);

// line old: forger scan + map over a 10k label; new caps at 120 first.
const bigLabel = 'x'.repeat(9999) + '\n';
const lineOld = () => [...bigLabel].map(c => (c === '\n' ? ' ' : c)).join('');
const lineNew = () => [...bigLabel.slice(0, 120)].map(c => (c === '\n' ? ' ' : c)).join('');
row('element line 10k label', lineOld, lineNew, 20000);
console.log('cont27 ok');
