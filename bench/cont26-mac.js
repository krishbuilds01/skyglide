// Cont26 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Marks.select dedupe grid was TRIED and reverted: 0.2x in mirror
//    (cap 40 scan finds a near mark early; grid overhead loses).
// 2) LocalBrain.contentText: join 16 huge parts whole vs stop at 64k cap.
// 3) AudioIO early queue: removeFirst shifting vs head index.
// 4) LocalBrain.toolName accuracy row (~1.0x expected).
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

// 400 controls spread out, cap 40 marks: most elements scan all 40.
const els = Array.from({ length: 400 }, (_, i) => ({ x: (i * 37) % 1000, y: (i * 91) % 1000 }));
function marksOld() {
  const marks = [];
  for (const e of els) {
    if (marks.length >= 40) break;
    if (marks.some(m => Math.abs(m.x - e.x) <= 6 && Math.abs(m.y - e.y) <= 6)) continue;
    marks.push(e);
  }
  return marks;
}
// Cap breaks early in both; to mirror a screen where early controls are
// disabled/off-scale, scan cost is on rejected elements before cap fills.
// Use elements that mostly duplicate: dedupe check runs for all 400.
const dupEls = Array.from({ length: 400 }, (_, i) => ({ x: 100 + (i % 5), y: 100 + (i % 3) }));
function marksScan() {
  const marks = [];
  for (const e of dupEls) {
    if (marks.length >= 40) break;
    if (marks.some(m => Math.abs(m.x - e.x) <= 6 && Math.abs(m.y - e.y) <= 6)) continue;
    marks.push(e);
  }
  return marks;
}
function marksGrid() {
  const marks = [], grid = new Map();
  for (const e of dupEls) {
    if (marks.length >= 40) break;
    const cx = Math.floor(e.x / 7), cy = Math.floor(e.y / 7);
    let near = false;
    for (let dx = -1; dx <= 1 && !near; dx++)
      for (let dy = -1; dy <= 1 && !near; dy++)
        near = (grid.get((cx + dx) * 1000 + cy + dy) || [])
          .some(m => Math.abs(m.x - e.x) <= 6 && Math.abs(m.y - e.y) <= 6);
    if (near) continue;
    const k = cx * 1000 + cy;
    if (!grid.has(k)) grid.set(k, []);
    grid.get(k).push(e);
    marks.push(e);
  }
  return marks;
}
assert.deepStrictEqual(marksGrid(), marksScan());
row('marks dedupe 400 dup controls', marksScan, marksGrid, 2000);

const parts = Array.from({ length: 16 }, () => 'a'.repeat(10000));
const joinOld = () => parts.join('');
const joinNew = () => {
  let out = '';
  for (const p of parts) {
    out += p.slice(0, 65536 - out.length);
    if (out.length >= 65536) break;
  }
  return out;
};
assert.strictEqual(joinNew().length, 65536);
row('contentText 16x10k parts', joinOld, joinNew, 2000);

function earlyOld() {
  const q = Array.from({ length: 600 }, () => 1600);
  let bytes = 600 * 1600;
  for (let i = 0; i < 600; i++) {
    q.push(1600); bytes += 1600;
    while (bytes > 48000 * 30 && q.length > 1) bytes -= q.shift();
  }
  return q.length;
}
function earlyNew() {
  const q = Array.from({ length: 600 }, () => 1600);
  let bytes = 600 * 1600, head = 0;
  for (let i = 0; i < 600; i++) {
    q.push(1600); bytes += 1600;
    while (bytes > 48000 * 30 && q.length - head > 1) { bytes -= q[head]; head++; }
    if (head > 128) { q.splice(0, head); head = 0; }
  }
  return q.length - head;
}
row('early queue 600 chunks at cap', earlyOld, earlyNew, 2000);

// Accuracy: old name normalise vs toolName.
const nameOld = raw => raw.trim().toLowerCase().replaceAll(' ', '_').replaceAll('-', '_');
function toolName(raw) {
  let out = '', sep = true;
  for (const ch of raw.slice(0, 64)) {
    if (' -._\t'.includes(ch)) { if (!sep) { out += '_'; sep = true; } }
    else if (ch >= 'A' && ch <= 'Z') {
      if (!sep && /[a-z]/.test(out.at(-1) || '')) out += '_';
      out += ch.toLowerCase(); sep = false;
    } else { out += ch.toLowerCase(); sep = false; }
  }
  return out.replace(/_+$/, '');
}
assert.strictEqual(nameOld('click  named'), 'click__named'); // the bug
assert.strictEqual(toolName('click  named'), 'click_named');
assert.strictEqual(toolName('clickNamed'), 'click_named');
assert.strictEqual(toolName('click.named'), 'click_named');
row('toolName (accuracy)', () => nameOld('click  named'), () => toolName('click  named'), 20000);
console.log('cont26 ok');
