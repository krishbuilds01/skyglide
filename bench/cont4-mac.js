// Cont4 Mac batch bench. JS mirrors of the Swift hot paths, labelled:
// absolute numbers are this VM's JS, the ratios/counts are the point.
// 1) Observation.chunk rank: recomputed in sort comparator vs precomputed.
// 2) Instant parse: commandStarts/blocked sets rebuilt per segment vs static.
// 3) Value signature hash: unbounded field text vs capped prefix+count.
// 4) Correctness mirrors: confirm single-use, cancelled queue filter,
//    backspace chunking past the 50-press cap, cache freshness window.
const assert = require('assert');
function bench(fn, rounds) {
  const t0 = process.hrtime.bigint();
  for (let r = 0; r < rounds; r++) fn();
  return Number(process.hrtime.bigint() - t0) / 1e6 / rounds;
}

// --- 1) chunk rank ---
const lines = Array.from({ length: 88 }, (_, i) =>
  i % 3 ? `Button "Label ${i}" @${i * 10},${i * 7}` : `[${i}] StaticText "Text ${i}" @1,2`);
function rank(line) {
  if (line.startsWith('[')) line = line.slice(line.indexOf(']') + 1).trim();
  if (/^(StaticText|Image|Text )/.test(line)) return 2;
  if (line.startsWith('MenuBarItem')) return 1;
  return 0;
}
const oldChunk = () => lines.map((l, i) => [l, i])
  .sort((a, b) => rank(a[0]) - rank(b[0]) || a[1] - b[1]).map(x => x[0]);
const newChunk = () => lines.map((l, i) => [rank(l), i, l])
  .sort((a, b) => a[0] - b[0] || a[1] - b[1]).map(x => x[2]);
assert.deepStrictEqual(oldChunk(), newChunk());
const oc = bench(oldChunk, 3000), nc = bench(newChunk, 3000);
console.log(`Observation.chunk rank [JS mirror]: comparator ${oc.toFixed(4)}ms vs precomputed ${nc.toFixed(4)}ms (${(oc / nc).toFixed(1)}x)`);

// --- 2) instant sets ---
const parts = ['open youtube', 'search mr beast', 'scroll down'];
const oldParse = () => parts.map(p => {
  const blocked = ["don't", 'dont', 'do not', 'not', 'never', 'should', 'what', 'why', 'how', 'when', 'where', 'who', 'is', 'are', 'did', 'stop', 'wait', 'no', 'nope'];
  const starts = new Set(['open', 'launch', 'start', 'go', 'goto', 'visit', 'search', 'google', 'play', 'scroll', 'click', 'tap', 'press', 'close', 'refresh', 'reload', 'switch', 'zoom', 'volume', 'mute', 'pause', 'undo', 'redo', 'copy', 'select', 'show', 'bring', 'look', 'page', 'new', 'next', 'previous']);
  return !blocked.some(b => p.startsWith(b + ' ')) && starts.has(p.split(' ')[0]);
});
const BLOCKED = ["don't", 'dont', 'do not', 'not', 'never', 'should', 'what', 'why', 'how', 'when', 'where', 'who', 'is', 'are', 'did', 'stop', 'wait', 'no', 'nope'];
const STARTS = new Set(['open', 'launch', 'start', 'go', 'goto', 'visit', 'search', 'google', 'play', 'scroll', 'click', 'tap', 'press', 'close', 'refresh', 'reload', 'switch', 'zoom', 'volume', 'mute', 'pause', 'undo', 'redo', 'copy', 'select', 'show', 'bring', 'look', 'page', 'new', 'next', 'previous']);
const newParse = () => parts.map(p =>
  !BLOCKED.some(b => p.startsWith(b + ' ')) && STARTS.has(p.split(' ')[0]));
assert.deepStrictEqual(oldParse(), newParse());
const op = bench(oldParse, 20000), np = bench(newParse, 20000);
console.log(`Instant sets [JS mirror]: rebuilt ${op.toFixed(4)}ms vs static ${np.toFixed(4)}ms (${(op / np).toFixed(1)}x)`);

// --- 3) signature hash cap ---
const big = 'x'.repeat(200000);
const hash = s => { let h = 1469598103934665603n; for (let i = 0; i < s.length; i++) { h ^= BigInt(s.charCodeAt(i)); h = (h * 1099511628211n) & ((1n << 64n) - 1n); } return h; };
const oh = bench(() => hash(big), 50), nh = bench(() => hash(big.slice(0, 4096) + ':' + big.length), 50);
console.log(`AX value signature [JS mirror]: 200k chars ${oh.toFixed(3)}ms vs capped 4k+count ${nh.toFixed(4)}ms (${(oh / nh).toFixed(0)}x)`);
assert.notStrictEqual(hash('a'.repeat(5000)), hash('a'.repeat(5000).slice(0, 4096) + ':5000')); // count rides along

// --- correctness mirrors ---
// Confirm approval is single-use: first dangerous action consumes it.
let approvedAt = Date.now();
const gate = () => { const ok = Date.now() - approvedAt <= 180000; if (ok) approvedAt = 0; return ok; };
assert(gate() === true && gate() === false);
// Cancelled queued batch never runs; running batch cancel only if it is running.
const queue = [[{ id: 'a' }], [{ id: 'b' }, { id: 'c' }]];
const cancelled = new Set(['b', 'c']);
const kept = queue.map(b => b.filter(c => !cancelled.has(c.id))).filter(b => b.length);
assert.deepStrictEqual(kept, [[{ id: 'a' }]]);
// Undo backspace chunks past Computer.press cap of 50.
const chunks = n => { const out = []; while (n > 0) { out.push(Math.min(50, n)); n -= 50; } return out; };
assert.deepStrictEqual(chunks(130), [50, 50, 30]);
assert.deepStrictEqual(chunks(0), []);
// click_named freshness: 120s window, not 600s.
const fresh = ageS => ageS < 120;
assert(fresh(119) && !fresh(121) && !fresh(599));
// Disabled controls: no mark, no cache, line says so.
const els = [{ role: 'Button', label: 'Save', enabled: false }, { role: 'Button', label: 'Open', enabled: true }];
assert.deepStrictEqual(els.filter(e => e.enabled).map(e => e.label), ['Open']);
console.log('accuracy mirrors: confirm single-use, cancelled queue, backspace chunks, 120s cache, disabled skip OK');
