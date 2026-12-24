// Cont6 Mac batch bench. JS mirrors, labelled: ratios/counts are the point.
// 1) mic send: JSON dict serialize vs manual JSON string (20 chunks/s).
// 2) ToolResult.failed: lowercasing whole 8k result vs head-only.
// 3) resolveCached prefix: interpolating "app|query" per entry vs hoisted.
// 4) snapped: sort all candidates vs single-pass best/second.
// 5) AudioQueue: removeFirst shift vs head index at 30s cap.
// 6) Frame diff: changed()+changedRegion() two scans vs one pass.
// 7) Computer.match: filter+min twice vs single pass.
// 8) Instant.clean fast path + parseIntents regex skip.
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

// 1) 50ms mic chunk = 800 samples = 1600B -> ~2136 base64 chars.
const b64 = Buffer.alloc(1600, 7).toString('base64');
const oldSend = () => JSON.stringify({ realtimeInput: { audio: { mimeType: 'audio/pcm;rate=16000', data: b64 } } });
const newSend = () => '{"realtimeInput":{"audio":{"mimeType":"audio/pcm;rate=16000","data":"' + b64 + '"}}}';
assert.strictEqual(oldSend(), newSend());
row('mic send JSON', oldSend, newSend, 20000);

// 2) read_file result checked for failure on every batch.
const big = 'Lorem ipsum dolor sit amet '.repeat(300); // ~8100 chars
const prefixes = ['error:', 'failed:', 'failure:', 'not found', 'ambiguous', 'no field',
  'partial:', 'no fresh', 'nothing matching', 'no routine named', 'cannot read', 'overlay gone'];
const oldFailed = raw => {
  const r = raw.trim().toLowerCase();
  if (r === 'cancelled' || r === 'canceled') return true;
  return prefixes.some(p => r.startsWith(p));
};
const newFailed = raw => {
  // Swift: drop leading/trailing whitespace as substrings (no copy),
  // lowercase only the 32-char head.
  let lo = 0, hi = raw.length;
  while (lo < hi && /\s/.test(raw[lo])) lo++;
  while (hi > lo && /\s/.test(raw[hi - 1])) hi--;
  const s = raw.slice(lo, hi);
  if (s.length <= 9 && (s.toLowerCase() === 'cancelled' || s.toLowerCase() === 'canceled')) return true;
  const head = s.slice(0, 32).toLowerCase();
  return prefixes.some(p => head.startsWith(p));
};
for (const t of [big, 'error: nope', ' Cancelled ', 'cancelled schedule x', 'done', 'No fresh control'])
  assert.strictEqual(oldFailed(t), newFailed(t), t);
row('failed() on 8k result', () => oldFailed(big), () => newFailed(big), 20000);

// 3) prefix resolve over a 200-entry cache.
const cache = {};
for (let i = 0; i < 200; i++) cache[`Chrome|label ${i}`] = { app: 'Chrome', at: 0 };
const oldResolve = () => Object.entries(cache).filter(([k, v]) =>
  v.app === 'Chrome' && k.startsWith(`${'Chrome'}|${'set'}`));
const newResolve = () => { const p = 'Chrome|set';
  return Object.entries(cache).filter(([k, v]) => v.app === 'Chrome' && k.startsWith(p)); };
assert.deepStrictEqual(oldResolve(), newResolve());
row('resolve prefix 200 entries', oldResolve, newResolve, 5000);

// 4) snap candidates.
const cands = Array.from({ length: 48 }, (_, i) => ({
  x: (i * 37) % 900, y: (i * 53) % 700, w: 40 + (i % 5) * 30, role: 'Button' }));
const oldSnap = () => cands.map(c => {
    const radius = Math.min(64, Math.max(20, 0.65 * c.w));
    const d = Math.hypot(c.x - 100, c.y - 100);
    return d <= radius ? [c, d / radius] : null;
  }).filter(Boolean).sort((a, b) => a[1] - b[1])[0];
const newSnap = () => { let best = null, second = null;
  for (const c of cands) {
    const radius = Math.min(64, Math.max(20, 0.65 * c.w));
    const d = Math.hypot(c.x - 100, c.y - 100);
    if (d > radius) continue;
    const s = d / radius;
    if (!best || s < best[1]) { second = best; best = [c, s]; }
    else if (!second || s < second[1]) second = [c, s];
  }
  return best; };
assert.deepStrictEqual(oldSnap(), newSnap());
row('snapped 48 candidates', oldSnap, newSnap, 20000);

// 5) AudioQueue at cap: 600 chunks of 50ms, push one more.
const chunk = Buffer.alloc(1600);
const oldQueue = () => { const q = Array(600).fill(chunk); let secs = 30;
  q.push(chunk); secs += 0.05;
  while (secs > 30 && q.length > 1) secs -= q.shift().length / 32000;
  return q.length; };
const newQueue = () => { const q = Array(600).fill(chunk); let secs = 30, head = 0;
  q.push(chunk); secs += 0.05;
  while (secs > 30 && q.length - head > 1) secs -= q[head++].length / 32000;
  return q.length - head; };
assert.strictEqual(oldQueue(), newQueue());
row('audio queue push at cap', oldQueue, newQueue, 20000);

// 6) fingerprint diff 48x30.
const a = new Uint8Array(1440).fill(100), b = new Uint8Array(1440).fill(100);
for (let i = 200; i < 260; i++) b[i] = 200;
function oldDiff() {
  let moved = 0, changed = false;
  for (let i = 0; i < 1440; i++) if (Math.abs(a[i] - b[i]) > 10) { if (++moved >= 4) { changed = true; break; } }
  let minX = 48, maxX = -1;
  for (let y = 0; y < 30; y++) for (let x = 0; x < 48; x++)
    if (Math.abs(a[y * 48 + x] - b[y * 48 + x]) > 10) { minX = Math.min(minX, x); maxX = Math.max(maxX, x); }
  return [changed, minX, maxX];
}
function newDiff() {
  let moved = 0, minX = 48, maxX = -1;
  for (let y = 0; y < 30; y++) for (let x = 0; x < 48; x++)
    if (Math.abs(a[y * 48 + x] - b[y * 48 + x]) > 10) {
      moved++; minX = Math.min(minX, x); maxX = Math.max(maxX, x); }
  return [moved >= 4, minX, maxX];
}
assert.deepStrictEqual(oldDiff(), newDiff());
row('frame diff 1440 cells', oldDiff, newDiff, 20000);

// 7) app match over ~200 installed apps.
const apps = Array.from({ length: 200 }, (_, i) => ({ plain: `appnumber${i}`, url: i }));
apps.push({ plain: 'googlechrome', url: 'chrome' });
const oldMatch = () => apps.find(x => x.plain === 'chrome')?.url
  ?? apps.filter(x => x.plain.startsWith('chrome')).sort((p, q) => p.plain.length - q.plain.length)[0]?.url
  ?? apps.filter(x => x.plain.includes('chrome')).sort((p, q) => p.plain.length - q.plain.length)[0]?.url;
const newMatch = () => { let pre = null, inc = null;
  for (const x of apps) {
    if (x.plain === 'chrome') return x.url;
    if (x.plain.startsWith('chrome')) { if (!pre || x.plain.length < pre.plain.length) pre = x; }
    else if (x.plain.includes('chrome')) { if (!inc || x.plain.length < inc.plain.length) inc = x; }
  }
  return (pre ?? inc)?.url; };
assert.strictEqual(oldMatch(), newMatch());
row('app match 201 apps', oldMatch, newMatch, 20000);

// 8) clean fast path: already-clean partials are the common case.
const clean = s => s.toLowerCase().replace(/[’‘]/g, "'").replace(/[.!?,;:]+$/, '')
  .split(/\s+/).filter(Boolean).join(' ');
const isClean = s => /^[a-z0-9' ]+$/.test(s) && !s.startsWith(' ') && !s.endsWith(' ') && !s.includes('  ');
const newClean = s => isClean(s) ? s : clean(s);
for (const t of ['open youtube', 'Open YouTube!', '  scroll   down ', "don't stop", 'hey skyglide'])
  assert.strictEqual(clean(t), newClean(t), t);
row('clean already-clean partial', () => clean('open youtube and scroll down'),
  () => newClean('open youtube and scroll down'), 50000);

console.log('accuracy mirrors: send/failed/resolve/snap/queue/diff/match/clean parity OK');
