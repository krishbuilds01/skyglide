// Cont20 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) SnapshotDiff scan-all+remove vs role+label buckets (400 entries).
// 2) flag Bool-only vs Bool/string/number (accuracy, ~1.0x expected).
// 3) number string parse plain vs grouped/trimmed (accuracy).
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

// 1) busy observe: 400 old, 400 new, mostly unique labels
const oldE = Array.from({ length: 400 }, (_, i) =>
  ({ role: 'Button', label: 'Item ' + i, x: i % 999, y: 100 }));
const newE = oldE.map(e => ({ ...e, x: e.x + 1 }));
function diffOld() {
  const unmatched = [...oldE]; let changes = 0;
  for (const entry of newE) {
    let best = -1, bestD = Infinity;
    unmatched.forEach((c, i) => {
      if (c.role !== entry.role || c.label !== entry.label) return;
      const d = Math.abs(c.x - entry.x) + Math.abs(c.y - entry.y);
      if (d < bestD) { best = i; bestD = d; }
    });
    if (best < 0) { changes++; continue; }
    unmatched.splice(best, 1);
  }
  return changes + unmatched.length;
}
function diffNew() {
  const buckets = new Map();
  oldE.forEach((e, i) => {
    const k = e.role + '\u0001' + e.label;
    if (!buckets.has(k)) buckets.set(k, []);
    buckets.get(k).push(i);
  });
  const used = new Set(); let changes = 0;
  for (const entry of newE) {
    let best = -1, bestD = Infinity;
    for (const i of buckets.get(entry.role + '\u0001' + entry.label) || []) {
      if (used.has(i)) continue;
      const c = oldE[i];
      const d = Math.abs(c.x - entry.x) + Math.abs(c.y - entry.y);
      if (d < bestD) { best = i; bestD = d; }
    }
    if (best < 0) { changes++; continue; }
    used.add(best);
  }
  return changes + (oldE.length - used.size);
}
assert.equal(diffOld(), diffNew());
row('snapshot diff 400', diffOld, diffNew, 2000);

// 2) flags from a local model
const flagOld = v => v === true;
const flagNew = v => v === true || v === 1 ||
  (typeof v === 'string' && ['true', 'yes', '1', 'on', 'y']
    .includes(v.trim().toLowerCase()));
for (const v of ['true', ' yes ', 1]) {
  assert.equal(flagOld(v), false, String(v));
  assert.equal(flagNew(v), true, String(v));
}
assert.equal(flagNew(2), false);
assert.equal(flagNew('off'), false);
row('flag value', () => flagOld('true'), () => flagNew('true'), 200000);

// 3) grouped string numbers; Bool is not 1
const numOld = v => typeof v === 'number' ? v : Number(v);
const numNew = v => typeof v === 'boolean' ? NaN
  : typeof v === 'number' ? v
  : Number(String(v).trim().replace(/[,_]/g, ''));
assert.equal(numOld(true), 1);
assert.ok(Number.isNaN(numNew(true)));
assert.ok(Number.isNaN(numOld(' 1,000 ')));
assert.equal(numNew(' 1,000 '), 1000);
row('number parse', () => numOld('500'), () => numNew('500'), 200000);
console.log('cont20 bench ok');
