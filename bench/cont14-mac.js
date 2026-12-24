// Cont14 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) SnapshotDiff grouped: 0.7x in JS at n=48 — NOT shipped, scan stays.
// 2) ToolResult head-only: ~1x JS; shipped for huge trailing-whitespace.
// 3) Marks grid buckets: 0.2x in JS — NOT shipped, contains-scan stays.
// 4) Quiet-mode silence alloc per second vs cached buffer.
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

// 1) SnapshotDiff: 48 old, 48 new, half moved
const mk = (i, dx) => ({role: 'Button', label: 'Item ' + i, x: i * 20 + dx, y: 100, sig: 'a'});
const oldE = Array.from({length: 48}, (_, i) => mk(i, 0));
const newE = Array.from({length: 48}, (_, i) => mk(i, i % 2 ? 30 : 0));
function oldDiff(oldL, newL) {
  const unmatched = [...oldL]; let total = 0;
  for (const e of newL) {
    let best = -1, bestD = Infinity;
    unmatched.forEach((c, idx) => {
      if (c.role === e.role && c.label === e.label) {
        const d = Math.abs(c.x - e.x) + Math.abs(c.y - e.y);
        if (d < bestD) { bestD = d; best = idx; }
      }
    });
    if (best < 0) { total++; continue; }
    unmatched.splice(best, 1);
    if (bestD > 6) total++;
  }
  return total + unmatched.length;
}
function newDiff(oldL, newL) {
  const groups = new Map();
  for (const c of oldL) {
    const k = c.role + '|' + c.label;
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(c);
  }
  let total = 0, left = oldL.length;
  for (const e of newL) {
    const g = groups.get(e.role + '|' + e.label);
    if (!g || !g.length) { total++; continue; }
    let best = 0, bestD = Infinity;
    g.forEach((c, idx) => {
      const d = Math.abs(c.x - e.x) + Math.abs(c.y - e.y);
      if (d < bestD) { bestD = d; best = idx; }
    });
    g.splice(best, 1); left--;
    if (bestD > 6) total++;
  }
  return total + left;
}
assert.equal(oldDiff(oldE, newE), newDiff(oldE, newE));
row('snapshot diff 48v48', () => oldDiff(oldE, newE), () => newDiff(oldE, newE), 2000);

// 2) ToolResult.failed on an 8000-char read_file result
const big = 'Chapter one. ' + 'x'.repeat(8000) + '   \n\n';
const prefixes = ['error:', 'failed:', 'not found', 'no fresh'];
const oldFailed = raw => {
  const r = raw.trim();
  if (r.length <= 9 && r.toLowerCase() === 'cancelled') return true;
  const head = r.slice(0, 32).toLowerCase();
  return prefixes.some(p => head.startsWith(p));
};
const newFailed = raw => {
  let i = 0;
  while (i < raw.length && /\s/.test(raw[i])) i++;
  const head = raw.slice(i, i + 32).toLowerCase();
  if (head.startsWith('cancelled') && raw.slice(i).trim().length <= 9) return true;
  return prefixes.some(p => head.startsWith(p));
};
assert.equal(oldFailed(big), newFailed(big));
assert.equal(newFailed('  cancelled '), true);
assert.equal(newFailed('cancelled schedule x'), false);
row('toolresult failed 8k', () => oldFailed(big), () => newFailed(big), 2000);

// 3) Marks select: 128 elements, cap 40, near-dupes dropped
const els = Array.from({length: 128}, (_, i) => ({x: (i * 37) % 999, y: (i * 91) % 999}));
function oldSelect(list) {
  const marks = [];
  for (const e of list) {
    if (marks.length >= 40) break;
    if (marks.some(m => Math.abs(m.x - e.x) <= 6 && Math.abs(m.y - e.y) <= 6)) continue;
    marks.push(e);
  }
  return marks;
}
function newSelect(list) {
  const marks = [], cells = new Map();
  for (const e of list) {
    if (marks.length >= 40) break;
    const cx = Math.floor(e.x / 7), cy = Math.floor(e.y / 7);
    let dupe = false;
    for (let dx = -1; dx <= 1 && !dupe; dx++) for (let dy = -1; dy <= 1; dy++) {
      const cell = cells.get((cx + dx) + ',' + (cy + dy)) || [];
      if (cell.some(m => Math.abs(m.x - e.x) <= 6 && Math.abs(m.y - e.y) <= 6)) { dupe = true; break; }
    }
    if (dupe) continue;
    marks.push(e);
    const k = cx + ',' + cy;
    if (!cells.has(k)) cells.set(k, []);
    cells.get(k).push(e);
  }
  return marks;
}
assert.deepEqual(oldSelect(els), newSelect(els));
row('marks select 128', () => oldSelect(els), () => newSelect(els), 2000);

// 4) quiet silence: fresh 32KB buffer each tick vs cached
const cached = Buffer.alloc(32000);
let sink = 0;
row('quiet silence alloc', () => { sink += Buffer.alloc(32000).length; },
    () => { sink += cached.length; }, 2000);
assert.ok(sink > 0);
console.log('cont14 bench ok');

// 5) AX label cap-then-trim: JS slice is O(1) view, Swift trim copies;
//    shipped for allocation, no JS ratio claimed.

// 6) snap candidates: map to tuples then map again vs one pass
const cache = Array.from({length: 48}, (_, i) => ({x: i * 20, y: 100, w: 40, h: 20, role: 'Button'}));
const oldSnap = () => cache.map(h => ({c: [h.x, h.y], s: [h.w, h.h], r: h.role, h}))
  .map(c => ({centre: c.c, size: c.s, role: c.r}));
const newSnap = () => cache.map(h => ({centre: [h.x, h.y], size: [h.w, h.h], role: h.role}));
assert.equal(oldSnap().length, newSnap().length);
row('snap candidates 48', oldSnap, newSnap, 2000);
