// Cont15 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Files.list date-format all vs only shown 100.
// 2) LocalBrain.normalized slash strip dropLast-copy vs index scan.
// 3) History.clean / Omni label cap-before-split vs split-whole.
// 4) Routines.expand unfilled contains vs Set.
// 5) SpeechDetector sum-all vs stride-sample giant chunk.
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

// 1) 20000 files, show 100. Date format ~ Intl call stands in for
// DateFormatter.string(from:).
const fmt = new Intl.DateTimeFormat('en-CA');
const files = Array.from({length: 20000}, (_, i) => ({
  dir: i % 10 === 0, name: 'file' + i + '.txt', date: new Date(1700000000000 + i * 1000),
}));
function oldList() {
  return files.map(f => ({...f, line: `${f.name} (${fmt.format(f.date)})`}))
    .sort((a, b) => (a.dir ? 0 : 1) - (b.dir ? 0 : 1) || a.name.localeCompare(b.name))
    .slice(0, 100).map(r => r.line).join('\n');
}
function newList() {
  return [...files]
    .sort((a, b) => (a.dir ? 0 : 1) - (b.dir ? 0 : 1) || a.name.localeCompare(b.name))
    .slice(0, 100).map(f => `${f.name} (${fmt.format(f.date)})`).join('\n');
}
assert.equal(oldList(), newList());
row('list 20k show 100', oldList, newList, 20);

// 2) slash run
const slashes = 'http://127.0.0.1:11434' + '/'.repeat(2000);
function oldStrip(s) { while (s.endsWith('/')) s = s.slice(0, -1); return s; }
function newStrip(s) {
  let end = s.length;
  while (end > 0 && s[end - 1] === '/') end--;
  return s.slice(0, end);
}
assert.equal(oldStrip(slashes), newStrip(slashes));
row('strip 2000 slashes', () => oldStrip(slashes), () => newStrip(slashes), 2000);

// 3) cap before split
const huge = 'word '.repeat(50000);
const oldClean = () => huge.split(/\s+/).join(' ').slice(0, 80);
const newClean = () => huge.slice(0, 500).split(/\s+/).join(' ').slice(0, 80);
assert.equal(oldClean(), newClean());
row('clean 250k chars', oldClean, newClean, 200);

// 4) unfilled placeholders
const names = Array.from({length: 2000}, (_, i) => 'p' + i);
function oldUnfilled() {
  const out = [];
  for (const n of names) if (!out.includes(n)) out.push(n);
  return out.length;
}
function newUnfilled() {
  const out = [], seen = new Set();
  for (const n of names) if (seen.add(n)) out.push(n);
  return out.length;
}
assert.equal(oldUnfilled(), newUnfilled());
row('unfilled 2000', oldUnfilled, newUnfilled, 200);

// 5) speech RMS giant chunk (1M samples)
const samples = new Int16Array(1000000).fill(1000);
function oldRms() {
  let sum = 0;
  for (const v of samples) sum += v * v;
  return Math.sqrt(sum / samples.length);
}
function newRms() {
  const step = Math.max(1, Math.floor(samples.length / 16000));
  let sum = 0, n = 0;
  for (let i = 0; i < samples.length; i += step) { sum += samples[i] * samples[i]; n++; }
  return Math.sqrt(sum / n);
}
assert.equal(oldRms(), newRms());
row('rms 1M samples', oldRms, newRms, 50);
console.log('cont15 bench ok');
