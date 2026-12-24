// Cont11 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) SpeechDetector RMS float-divide/sample vs integer sum of squares.
// 2) Routines.expand rescan-per-placeholder vs single pass.
// 3) LocalBrain.parse grapheme array+copy vs byte scan.
// 4) Overlay.tail count+suffix vs walk-back (JS: length+slice proxy).
// 5) Mic chunk push+drain alloc vs direct send (alloc proxy).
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

// 1) RMS over an 800-sample chunk
const pcm = new Int16Array(800).map((_, i) => Math.sin(i * 0.2) * 16000);
const oldRms = () => { let s = 0; for (const v of pcm) { const x = v / 32768; s += x * x; } return Math.sqrt(s / pcm.length); };
const newRms = () => { let s = 0; for (const v of pcm) s += v * v; return Math.sqrt(s / pcm.length) / 32768; };
assert.ok(Math.abs(oldRms() - newRms()) < 1e-9);
row('detector rms', oldRms, newRms, 20000);

// 2) expand: old rescanned from the top after every replacement
const steps = 'Email {{recipient}} about {{subject}}, then {{action}} and {{signoff}} '.repeat(4);
const vals = { recipient: 'Sam', subject: 'Hi, there', action: 'send', signoff: 'Krishna' };
const oldExpand = () => {
  let out = steps;
  for (;;) {
    const open = out.indexOf('{{'); if (open < 0) break;
    const close = out.indexOf('}}', open); if (close < 0) break;
    const name = out.slice(open + 2, close).trim().toLowerCase();
    out = out.slice(0, open) + (vals[name] ?? out.slice(open, close + 2)) + out.slice(close + 2);
    if (!(name in vals)) break;
  }
  return out;
};
const newExpand = () => {
  let out = '', rest = steps;
  for (;;) {
    const open = rest.indexOf('{{'); if (open < 0) break;
    const close = rest.indexOf('}}', open); if (close < 0) break;
    const name = rest.slice(open + 2, close).trim().toLowerCase();
    out += rest.slice(0, open) + (vals[name] ?? rest.slice(open, close + 2));
    rest = rest.slice(close + 2);
  }
  return out + rest;
};
assert.strictEqual(oldExpand(), newExpand());
row('routine expand', oldExpand, newExpand, 20000);

// 3) parse scan: char array + join copy vs byte scan (Buffer proxy)
const reply = 'prose '.repeat(50) + JSON.stringify({ say: 'Opening Safari now', tools: [{ name: 'open_app', args: { name: 'Safari' } }], done: false });
const oldScan = () => {
  const chars = [...reply.slice(0, 65536)];
  for (let start = 0; start < chars.length; start++) {
    if (chars[start] !== '{') continue;
    let depth = 0, inS = false, esc = false, end = -1;
    for (let i = start; i < chars.length; i++) {
      const c = chars[i];
      if (inS) { if (esc) esc = false; else if (c === '\\') esc = true; else if (c === '"') inS = false; }
      else if (c === '"') inS = true;
      else if (c === '{') depth++;
      else if (c === '}' && --depth === 0) { end = i; break; }
    }
    if (end >= 0) { try { return JSON.parse(chars.slice(start, end + 1).join('')); } catch { /* next */ } }
  }
};
const newScan = () => {
  const bytes = Buffer.from(reply.slice(0, 65536));
  for (let start = 0; start < bytes.length; start++) {
    if (bytes[start] !== 0x7b) continue;
    let depth = 0, inS = false, esc = false, end = -1;
    for (let i = start; i < bytes.length; i++) {
      const c = bytes[i];
      if (inS) { if (esc) esc = false; else if (c === 0x5c) esc = true; else if (c === 0x22) inS = false; }
      else if (c === 0x22) inS = true;
      else if (c === 0x7b) depth++;
      else if (c === 0x7d && --depth === 0) { end = i; break; }
    }
    if (end >= 0) { try { return JSON.parse(bytes.subarray(start, end + 1).toString()); } catch { /* next */ } }
  }
};
assert.deepStrictEqual(oldScan(), newScan());
row('local parse scan', oldScan, newScan, 20000);

// 4) tail of a growing reply
const said = 'word '.repeat(2000);
const oldTail = () => { if (said.length <= 280) return said; const end = said.slice(-280); return '…' + end.slice(end.indexOf(' ') + 1); };
const newTail = () => { const end = said.slice(said.length - 280); return '…' + end.slice(end.indexOf(' ') + 1); };
assert.strictEqual(oldTail(), newTail());
row('caption tail', oldTail, newTail, 50000);

// 5) mic queue push+drain vs direct (alloc proxy)
const chunk = Buffer.alloc(1600);
let sink = 0;
const oldMic = () => { const q = []; q.push(chunk); const drained = q.splice(0); for (const c of drained) sink += c.length; };
const newMic = () => { sink += chunk.length; };
row('mic chunk handoff', oldMic, newMic, 100000);
console.log('sink', sink);
console.log('cont11 mirrors ok');
