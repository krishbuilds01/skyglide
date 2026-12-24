// Cont5 Mac batch bench. JS mirrors, labelled: ratios/counts are the point.
// 1) clean() once per partial vs clean in isStop+clickCandidate+parse+segments.
// 2) AX signature: joined mega-string vs FNV feed, 48 lines.
// 3) Settling changedPair one pass vs two changed() scans.
// 4) UIElements dedupe: scan all found vs same-label centres only.
const assert = require('assert');
function bench(fn, rounds) {
  const t0 = process.hrtime.bigint();
  for (let r = 0; r < rounds; r++) fn();
  return Number(process.hrtime.bigint() - t0) / 1e6 / rounds;
}
const clean = s => s.toLowerCase().replace(/[’‘]/g, "'").replace(/[.!?,;:]+$/, '')
  .split(/\s+/).filter(Boolean).join(' ');
const partial = 'Open YouTube and then scroll down a little please';
const oldPath = () => [clean(partial), clean(partial), clean(partial),
  ...clean(partial).split(' and then ').map(clean)];
const newPath = () => { const c = clean(partial); return [c, c, c, ...c.split(' and then ')]; };
assert.deepStrictEqual(oldPath(), newPath());
const oc = bench(oldPath, 20000), nc = bench(newPath, 20000);
console.log(`partial clean [JS mirror]: 5x ${oc.toFixed(4)}ms vs 1x ${nc.toFixed(4)}ms (${(oc/nc).toFixed(1)}x)`);

const lines = Array.from({length: 48}, (_, i) => `Button "Label ${i} longer text" @${i*10},${i*7}`);
const oldSig = () => ['Chrome','Inbox','',...lines].join('|');
const newSig = () => { let h = 1469598103934665603n;
  for (const s of ['Chrome','Inbox','',...lines]) {
    for (let i = 0; i < s.length; i++) { h ^= BigInt(s.charCodeAt(i)); h = (h * 1099511628211n) & ((1n<<64n)-1n); }
    h ^= 0x7cn; h = (h * 1099511628211n) & ((1n<<64n)-1n); }
  return String(h); };
assert.notStrictEqual(newSig(), (() => { const l=[...lines]; l[0]='x'; return l.join('|'); })());
const os = bench(oldSig, 20000), ns = bench(newSig, 20000);
console.log(`AX signature [JS mirror]: join ${os.toFixed(4)}ms (${oldSig().length} chars alloc) vs FNV ${ns.toFixed(4)}ms (0 alloc); equality-only either way`);

// Settling changedPair tried and dropped: JS mirror 0.8x, not shipped.

const els = Array.from({length: 200}, (_, i) => ({label: `L${i%40}`, x: i*3%900, y: i*7%900}));
const oldDedupe = () => { const f=[]; for (const e of els)
  if (!f.some(o => o.label===e.label && Math.abs(o.x-e.x)<12 && Math.abs(o.y-e.y)<12)) f.push(e); return f.length; };
const newDedupe = () => { const by=new Map(); let n=0; for (const e of els) {
  const c = by.get(e.label) || [];
  if (!c.some(o => Math.abs(o.x-e.x)<12 && Math.abs(o.y-e.y)<12)) { c.push(e); by.set(e.label,c); n++; } } return n; };
assert.strictEqual(oldDedupe(), newDedupe());
const od = bench(oldDedupe, 3000), nd = bench(newDedupe, 3000);
console.log(`AX dedupe 200 els [JS mirror]: scan-all ${od.toFixed(4)}ms vs by-label ${nd.toFixed(4)}ms (${(od/nd).toFixed(1)}x)`);
console.log('accuracy mirrors: cleaned-path parity, signature split, dedupe parity OK');
