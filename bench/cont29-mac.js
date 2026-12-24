// Cont29 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Cap-before-trim lost values behind leading floods (Files, Browser,
// Keys, LocalBrain, Computer, Tiling, Finds confirm gate, route).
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
const sp = n => ' '.repeat(n);
// Settings.trimmed mirror: bounded leading scan, then cap, then trim.
function trimmed(raw, cap) {
  let i = 0;
  while (i < raw.length && i < 100000 && /\s/.test(raw[i])) i++;
  return raw.slice(i, i + cap).trim();
}
const oldCap = (raw, cap) => raw.slice(0, cap).trim();

// Accuracy: every flooded value was empty/refused before.
for (const [raw, cap, want] of [
  [sp(5000) + '~/Downloads', 4096, '~/Downloads'],
  [sp(600) + 'report.pdf', 500, 'report.pdf'],
  [sp(300) + 'cmd+shift+t', 200, 'cmd+shift+t'],
  [sp(600) + 'http://127.0.0.1:11434', 500, 'http://127.0.0.1:11434'],
  [sp(3000) + 'Done', 2000, 'Done'],
  [sp(300) + 'Chrome', 200, 'Chrome'],
  [sp(200) + 'left', 100, 'left'],
  [sp(100) + 'WhatsApp', 80, 'WhatsApp'],
  [sp(200) + 'cmd+enter', 120, 'cmd+enter'],
  [sp(200) + 'wifi', 120, 'wifi'],
]) {
  assert.strictEqual(oldCap(raw, cap), '');
  assert.strictEqual(trimmed(raw, cap), want);
}
// webURL: guard before trim refused; cap+1 still refuses over-long.
assert.ok(Buffer.byteLength(sp(5000) + 'example.com') > 4096);
assert.strictEqual(trimmed(sp(5000) + 'example.com', 4097),
  'example.com');
assert.ok(trimmed('example.com/' + 'a'.repeat(5000), 4097).length > 4096);
// toolName: separator flood filled prefix(64).
const toolOld = raw => raw.slice(0, 64).replace(/^[_\s.-]+/, '');
function toolNew(raw) {
  let out = '', scanned = 0;
  for (const ch of raw) {
    if (++scanned > 100000 && !out) break;
    if (out.length >= 64) break;
    if (' _.-\t'.includes(ch)) { if (out && !out.endsWith('_')) out += '_'; }
    else out += ch.toLowerCase();
  }
  return out.replace(/_$/, '');
}
assert.strictEqual(toolOld('_'.repeat(100) + 'click_named'), '');
assert.strictEqual(toolNew('_'.repeat(100) + 'click_named'),
  'click_named');
// Confirm gate: newline past 8192 spaces still sends.
const nlOld = t => t.slice(0, 8192).includes('\n');
const nlNew = t => t.includes('\n');
assert.strictEqual(nlOld(sp(9000) + '\nhello'), false);
assert.strictEqual(nlNew(sp(9000) + '\nhello'), true);
assert.strictEqual(nlNew(sp(9000) + 'hello'), false);

// Speed, normal input (no flood): trim-first must not tax the hot path.
const path = '~/Downloads/' + 'report-'.repeat(20) + 'final.pdf';
assert.strictEqual(oldCap(path, 4096), trimmed(path, 4096));
row('files.url normal path', () => oldCap(path, 4096),
  () => trimmed(path, 4096), 50000);
const keys = 'cmd+shift+t';
row('keys.parse cap normal', () => oldCap(keys, 200),
  () => trimmed(keys, 200), 100000);
const tool = 'click_named';
row('toolName normal', () => toolOld(tool), () => toolNew(tool), 100000);
// Flood input: bounded scan vs copying the cap of spaces.
const flooded = sp(5000) + '~/Downloads';
row('files.url flooded (accuracy)', () => oldCap(flooded, 4096),
  () => trimmed(flooded, 4096), 20000);
const msg = 'hello team, shipping today';
row('type newline scan normal', () => nlOld(msg), () => nlNew(msg),
  100000);
console.log('cont29 bench ok');
