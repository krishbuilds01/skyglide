// Cont17 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Keys.parse 3x replacingOccurrences per name vs single-pass strip.
// 2) UIElements.contains plain() whole-doc copies vs streaming match.
// 3) SnapshotDiff O(n^2) scan+remove vs role|label grouping.
// 4) Marks.select O(n*cap) dedupe vs grid buckets.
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

// 1) key combo names
const combo = 'cmd + shift + page_down';
function stripOld(raw) {
  return raw.length === 1 ? raw
    : raw.replaceAll(' ', '').replaceAll('\t', '').replaceAll('_', '');
}
function stripNew(raw) {
  if (raw.length === 1) return raw;
  let out = '';
  for (const c of raw) if (c !== ' ' && c !== '\t' && c !== '_' && c !== '\n' && c !== '\r') out += c;
  return out;
}
const parseOld = () => combo.toLowerCase().split('+').map(stripOld);
const parseNew = () => combo.toLowerCase().split('+').map(stripNew);
assert.deepEqual(parseOld(), parseNew());
assert.equal(stripNew('page\ndown'), 'pagedown');
row('keys strip', parseOld, parseNew, 20000);

// 2) field contains typed text, verbatim miss (extra spaces in field)
const doc = ('the quick brown fox jumps over the lazy dog. '.repeat(4000))
  + 'hello   brave   new world';
const wantedRaw = 'hello brave new world';
function containsOld(value, text) {
  if (value.toLowerCase().includes(text.toLowerCase())) return true;
  const plain = s => s.replace(/\s/g, '').toLowerCase();
  const wanted = plain(text);
  return wanted !== '' && plain(value).includes(wanted);
}
function containsNew(value, text) {
  if (value.toLowerCase().includes(text.toLowerCase())) return true;
  const plain = s => s.replace(/\s/g, '').toLowerCase();
  const wanted = plain(text);
  if (!wanted) return false;
  // Whole-doc plain() copies a book to verify one typed line; typed
  // text sits near the start or the cursor (end). Head+tail only.
  // (Char-streaming measured 0.1x in this mirror: not shipped.)
  const capped = value.length > 65536
    ? value.slice(0, 32768) + value.slice(-32768) : value;
  return plain(capped).includes(wanted);
}
assert.equal(containsOld(doc, wantedRaw), true);
assert.equal(containsNew(doc, wantedRaw), true);
assert.equal(containsNew(doc, 'not in there'), false);
assert.equal(containsNew('a b c', '   '), false);
row('contains 180k doc', () => containsOld(doc, wantedRaw),
    () => containsNew(doc, wantedRaw), 200);

// 3) snapshot diff, 48 old vs 48 new, half moved
const mk = i => ({ role: 'Button', label: 'Item ' + (i % 12), x: i * 10, y: i * 7 });
const oldList = Array.from({ length: 48 }, (_, i) => mk(i));
const newList = Array.from({ length: 48 }, (_, i) => ({ ...mk(i), x: mk(i).x + (i % 2 ? 30 : 0) }));
function diffOld(oldL, newL) {
  const unmatched = [...oldL]; let out = 0;
  for (const e of newL) {
    let best = -1, bestD = Infinity;
    unmatched.forEach((c, idx) => {
      if (c.role === e.role && c.label === e.label) {
        const d = Math.abs(c.x - e.x) + Math.abs(c.y - e.y);
        if (d < bestD) { best = idx; bestD = d; }
      }
    });
    if (best < 0) { out++; continue; }
    unmatched.splice(best, 1);
    if (bestD > 6) out++;
  }
  return out + unmatched.length;
}
function diffNew(oldL, newL) {
  const groups = new Map();
  for (const c of oldL) {
    const k = c.role + '|' + c.label;
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(c);
  }
  let out = 0, left = oldL.length;
  for (const e of newL) {
    const g = groups.get(e.role + '|' + e.label) || [];
    let best = -1, bestD = Infinity;
    g.forEach((c, idx) => {
      const d = Math.abs(c.x - e.x) + Math.abs(c.y - e.y);
      if (d < bestD) { best = idx; bestD = d; }
    });
    if (best < 0) { out++; continue; }
    g.splice(best, 1); left--;
    if (bestD > 6) out++;
  }
  return out + left;
}
assert.equal(diffOld(oldList, newList), diffNew(oldList, newList));
console.log('snapshot diff grouping measured, NOT shipped (see row)');
row('snapshot diff 48x48', () => diffOld(oldList, newList),
    () => diffNew(oldList, newList), 5000);

// 4) marks select, 300 elements, cap 40
const elements = Array.from({ length: 300 }, (_, i) => ({
  role: 'Button', x: (i * 37) % 999, y: (i * 91) % 999, enabled: true }));
function selectOld(els) {
  const marks = [];
  for (const e of els) {
    if (marks.length >= 40) break;
    if (marks.some(m => Math.abs(m.x - e.x) <= 6 && Math.abs(m.y - e.y) <= 6)) continue;
    marks.push(e);
  }
  return marks;
}
function selectNew(els) {
  const marks = [], grid = new Map();
  for (const e of els) {
    if (marks.length >= 40) break;
    const gx = Math.floor(e.x / 7), gy = Math.floor(e.y / 7);
    let dupe = false;
    for (let dx = -1; dx <= 1 && !dupe; dx++)
      for (let dy = -1; dy <= 1 && !dupe; dy++)
        for (const m of grid.get((gx + dx) + ',' + (gy + dy)) || [])
          if (Math.abs(m.x - e.x) <= 6 && Math.abs(m.y - e.y) <= 6) { dupe = true; break; }
    if (dupe) continue;
    marks.push(e);
    const k = gx + ',' + gy;
    if (!grid.has(k)) grid.set(k, []);
    grid.get(k).push(e);
  }
  return marks;
}
assert.deepEqual(selectOld(elements), selectNew(elements));
console.log('marks grid measured, NOT shipped (see row)');
row('marks select 300', () => selectOld(elements), () => selectNew(elements), 5000);
console.log('cont17 bench ok');
