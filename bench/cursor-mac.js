#!/usr/bin/env node
// Mac cursor responsiveness bench: command -> cursor-arrive -> click.
//   node bench/cursor-mac.js
// No Mac in CI, so this is a labelled mock corpus: glide durations come
// from the exact formulas in Computer.swift (asserted against the source
// below), parse/snap/cache-lookup costs are measured here in JS as a
// proxy, and model/glimpse/AX numbers are estimates from the code's own
// comments (glimpse ~60ms, AX read ~120ms, model first tool ~700ms).
// OLD = dec2a23 behaviour: longer glide, glimpse awaited after arrival
// before the press, no pre-move, no AX prefetch, screenshot settle.
// NEW = pre-move during speech/model, retarget with velocity continuity,
// atomic arrival click, AX-prefetched cache, AX verify before screenshot.
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const root = path.join(__dirname, '..');
const computer = fs.readFileSync(path.join(root, 'Sources/Skyglide/Computer.swift'), 'utf8');
const toolbox = fs.readFileSync(path.join(root, 'Sources/Skyglide/Toolbox.swift'), 'utf8');
const overlay = fs.readFileSync(path.join(root, 'Sources/Skyglide/Overlay.swift'), 'utf8');

// Guard: the mock must mirror the shipped constants, not drift from them.
assert(computer.includes('10 + 18 * log2(1 + distance / 160)'), 'glide formula drifted');
assert(computer.includes('min(fast ? 34 : 56'), 'glide caps drifted');
assert(computer.includes('distance > 800'), 'teleport threshold drifted');
assert(overlay.includes('/ 0.008'), 'overlay tau drifted');
assert(toolbox.includes('* 0.85'), 'pre-move fraction drifted');

const glideOld = (d, fast) => d <= 2 ? 0
  : Math.round(Math.min(fast ? 44 : 72, (14 + 24 * Math.log2(1 + d / 160)) * (fast ? 0.62 : 1)));
const glideNew = (d, fast) => d <= 2 ? 0
  : Math.round(Math.min(fast ? 34 : 56, (10 + 18 * Math.log2(1 + d / 160)) * (fast ? 0.62 : 1)));
const teleports = (d, fast) => fast && d > 800;

// Hermite segment, same math as Computer.GlideSegment.sample.
function sample(seg, now) {
  const t = Math.min(Math.max((now - seg.began) / seg.duration, 0), 1);
  if (t >= 1) return { point: seg.to, velocity: { x: 0, y: 0 } };
  const t2 = t * t, t3 = t2 * t;
  const h = [2 * t3 - 3 * t2 + 1, t3 - 2 * t2 + t, -2 * t3 + 3 * t2];
  const d = [6 * t2 - 6 * t, 3 * t2 - 4 * t + 1, -6 * t2 + 6 * t];
  const axis = (a, v, b) => {
    const m = v * seg.duration;
    return [h[0] * a + h[1] * m + h[2] * b,
            (d[0] * a + d[1] * m + d[2] * b) / seg.duration];
  };
  const [x, vx] = axis(seg.from.x, seg.velocity.x, seg.to.x);
  const [y, vy] = axis(seg.from.y, seg.velocity.y, seg.to.y);
  return { point: { x, y }, velocity: { x: vx, y: vy } };
}

// Retarget continuity check (mock of the Swift unit test).
{
  const first = { from: { x: 0, y: 0 }, velocity: { x: 4000, y: 0 },
                  to: { x: 500, y: 0 }, duration: 0.05, began: 0 };
  const mid = sample(first, 0.02);
  const second = { from: mid.point, velocity: mid.velocity,
                   to: { x: 500, y: 300 }, duration: 0.04, began: 0.02 };
  const start = sample(second, 0.02);
  assert(Math.abs(start.velocity.x - mid.velocity.x) < 0.001, 'velocity jump on retarget');
  assert.deepStrictEqual(sample(second, 0.06).point, { x: 500, y: 300 });
}

// Magnetic snap, same rule as Toolbox.snapped.
function snapped(point, candidates) {
  const scored = candidates
    .filter((c) => !['Slider', 'StaticText', 'Text'].includes(c.role))
    .map((c) => {
      const biggest = Math.max(c.size.w, c.size.h);
      const radius = biggest > 0 ? Math.min(64, Math.max(20, 0.65 * biggest)) : 24;
      const dist = Math.hypot(c.centre.x - point.x, c.centre.y - point.y);
      return { centre: c.centre, score: dist / radius, dist, radius };
    })
    .filter((c) => c.dist <= c.radius)
    .sort((a, b) => a.score - b.score);
  if (!scored.length) return null;
  if (scored.length > 1 && scored[1].score - scored[0].score < 0.12) return null;
  return scored[0].centre;
}

// Measured proxy: candidate parse + cache resolve + snap, per partial.
function median(fn, ops) {
  const times = [];
  for (let round = 0; round < 5; round++) {
    const t = process.hrtime.bigint();
    for (let i = 0; i < ops; i++) fn(i);
    times.push(Number(process.hrtime.bigint() - t) / 1e6 / ops);
  }
  return times.sort((a, b) => a - b)[2];
}
const cache = new Map();
for (let i = 0; i < 48; i++) {
  cache.set('app|control ' + i, { x: (i * 37) % 999, y: (i * 91) % 999, w: 60, h: 24 });
}
cache.set('app|save', { x: 820, y: 880, w: 90, h: 32 });
const partials = ['click the save button', 'tap settings', 'click set', 'open youtube'];
const parseMs = median((i) => {
  const m = partials[i % partials.length].match(/^(?:click|tap)(?: on)?(?: the)? (.+?)(?: button)?$/);
  const hit = m && cache.get('app|' + m[1]);
  if (hit) snapped({ x: hit.x + 18, y: hit.y - 9 },
    [{ centre: { x: hit.x, y: hit.y }, size: { w: hit.w, h: hit.h }, role: 'Button' }]);
}, 20000);

// Corpus: command -> arrive -> click. Model time is common to both and
// excluded from the delta; pre-move hides inside it (85% of the way
// during speech+model, remaining 15% after the tool call lands).
const EST = { glimpse: 60, axWalk: 120, settleShot: 110, settleAX: 30, clickHold: 12 };
const corpus = [
  ['click Save, 300px, balanced', 300, false, true],
  ['click Save, 900px, balanced', 900, false, true],
  ['click Save, 900px, fast (pre-move)', 900, true, true],
  ['click Settings, 1400px, fast (pre-move)', 1400, true, true],
  ['click Settings, 1400px, balanced', 1400, false, true],
  ['pixel click 500px, balanced (no label)', 500, false, false],
  ['pixel click 120px hop, fast', 120, true, false],
];
const rows = [];
for (const [name, dist, fast, named] of corpus) {
  // OLD: click_named was already a cache hit (no walk counted here;
  // prefetch's win is freshness + enabling the pre-move, not a walk
  // saved at click time). Full glide, glimpse awaited after arrival
  // before the press, screenshot settle.
  const oldMs = glideOld(dist, fast)
    + EST.glimpse + EST.clickHold + EST.settleShot;
  // NEW: AX prefetched during speech (0 at command time), pre-move
  // covers 85% before the tool call, atomic press on arrival, AX verify.
  const remaining = named ? dist * 0.15 : dist;
  const arrive = teleports(dist, fast) && !named ? 0 : glideNew(remaining, fast);
  const newMs = arrive + EST.clickHold + (named ? EST.settleAX : EST.settleShot);
  rows.push([name, oldMs, newMs]);
}

console.log('skyglide mac cursor bench (mock corpus, labelled) — ' + new Date().toISOString());
console.log(`partial parse+resolve+snap  ${parseMs.toFixed(4)}ms/op [measured JS proxy]`);
console.log('retarget velocity continuity  exact (Hermite) [mock, asserted]');
console.log('overlay follow  CADisplayLink 120Hz, tau 8ms (was timer 120Hz, tau 12ms) [code]');
for (const [name, oldMs, newMs] of rows) {
  console.log(`${name.padEnd(42)} old ${String(oldMs).padStart(4)}ms  new ${String(newMs).padStart(4)}ms  saved ${oldMs - newMs}ms [mock: formula glide + est glimpse/AX/settle]`);
}
const totalOld = rows.reduce((s, r) => s + r[1], 0);
const totalNew = rows.reduce((s, r) => s + r[2], 0);
console.log(`corpus total  old ${totalOld}ms  new ${totalNew}ms  saved ${totalOld - totalNew}ms (${Math.round(100 * (1 - totalNew / totalOld))}%) [mock]`);
assert(totalNew < totalOld, 'new path must beat old on the corpus');
