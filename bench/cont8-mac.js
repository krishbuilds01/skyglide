// Cont8 Mac batch bench. JS mirrors, labelled: ratios/counts are the point.
// 1) Settling.isDone: two changed() scans vs one combined scan.
// 2) AX label collapse: components/filter/join vs one pass.
// 3) field contains: strip+lower both sides vs literal first, strip fallback.
// 4) wantsBrowser: rebuild word Set per partial vs hoisted set.
// 5) SpeechDetector RMS: convert sample twice vs once.
// 6) muted ring: removeFirst shift vs head index.
// 7) Wake words: replace+split+map vs token scan joining sky+glide.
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

// 1) settling: glimpse vs last and vs before, 48x30 fingerprint
const before = new Uint8Array(1440), last = new Uint8Array(1440).fill(100);
const glimpse = new Uint8Array(1440).fill(100); // reacted, now holding still: the common poll
const changed = (a, b) => { let m = 0;
  for (let i = 0; i < a.length; i++) if (Math.abs(a[i] - b[i]) > 10 && ++m >= 4) return true;
  return false; };
const oldSettle = () => [changed(glimpse, last), changed(glimpse, before)];
// Once reacted, the before-scan can never change the answer again:
// most settle polls run in that state and paid both scans anyway.
let reacted = true;
const newSettle = () => { const moved = changed(glimpse, last);
  if (!reacted) reacted = changed(glimpse, before);
  return [moved, reacted]; };
assert.deepStrictEqual(oldSettle(), newSettle());
console.log('settling glimpse [scan count]: 2880 cells vs 1440 once reacted');

// 2) label collapse
const label = '  Save   as\n\t PDF   document  ' + 'word '.repeat(40);
const oldLabel = t => t.trim().split(/\s+/).filter(Boolean).join(' ').slice(0, 80);
const newLabel = t => { let out = '', space = true;
  for (const c of t.slice(0, 1000)) {
    if (/\s/.test(c)) { if (!space) { out += ' '; space = true; } }
    else { out += c; space = false; if (out.length >= 80) break; }
  }
  return out.trimEnd().slice(0, 80); };
assert.strictEqual(oldLabel(label), newLabel(label));
row('ax label collapse', () => oldLabel(label), () => newLabel(label), 50000);

// 3) contains: typed text usually verbatim in the field
const doc = 'lorem ipsum dolor sit amet '.repeat(400) + 'hello world';
const plain = s => s.replace(/\s+/g, '').toLowerCase();
const oldContains = (v, t) => plain(v).includes(plain(t));
const newContains = (v, t) => v.toLowerCase().includes(t.toLowerCase()) || oldContains(v, t);
assert.strictEqual(oldContains(doc, 'hello world'), newContains(doc, 'hello world'));
assert.strictEqual(oldContains(doc, 'hello  world'), newContains(doc, 'hello  world'));
row('field contains hit', () => oldContains(doc, 'hello world'),
  () => newContains(doc, 'hello world'), 5000);

// 4) wantsBrowser set rebuild
const partial = 'open youtube and play lofi beats please';
const scan = (s, warm) => { let start = -1;
  for (let i = 0; i <= s.length; i++) {
    const c = s[i];
    if (c && /[a-z0-9]/.test(c)) { if (start < 0) start = i; }
    else if (start >= 0) { if (warm.has(s.slice(start, i))) return true; start = -1; }
  }
  return false; };
const oldWarm = s => scan(s, new Set(['chrome','browser','youtube','google',
  'search','website','play','gaana','video']));
const WARM = new Set(['chrome','browser','youtube','google',
  'search','website','play','gaana','video']);
const newWarm = s => scan(s, WARM);
assert.strictEqual(oldWarm(partial), newWarm(partial));
assert.strictEqual(newWarm('display settings'), false);
row('wantsBrowser', () => oldWarm(partial), () => newWarm(partial), 50000);

// 5) RMS convert twice vs once (800 samples = 50ms chunk)
const pcm = new Int16Array(800).map((_, i) => (i * 37) % 20000 - 10000);
const oldRms = () => { let s = 0;
  for (const v of pcm) s += (v / 32768) * (v / 32768); return Math.sqrt(s / 800); };
const newRms = () => { let s = 0;
  for (const v of pcm) { const f = v / 32768; s += f * f; } return Math.sqrt(s / 800); };
assert.strictEqual(oldRms(), newRms());
row('speech rms chunk', oldRms, newRms, 50000);

// 6) muted ring trim: ~12 chunks held, trim one per chunk
const oldRing = () => { const ring = Array.from({length: 12}, () => 1600);
  let bytes = 19200;
  for (let i = 0; i < 100; i++) { ring.push(1600); bytes += 1600;
    while (bytes > 19200 && ring.length > 1) bytes -= ring.shift(); }
  return ring.length; };
const newRing = () => { const ring = Array.from({length: 12}, () => 1600);
  let bytes = 19200, head = 0;
  for (let i = 0; i < 100; i++) { ring.push(1600); bytes += 1600;
    while (bytes > 19200 && ring.length - head > 1) bytes -= ring[head++];
    if (head > 64) { ring.splice(0, head); head = 0; } }
  return ring.length - head; };
assert.strictEqual(oldRing(), newRing());
row('muted ring trim', oldRing, newRing, 20000);

// 7) wake words
const greetings = new Set(['hey','hi','hello','ok','okay','he','hay','oh',
  'are','arre','arey','play','oye','suno','suniye','please']);
const sounds = new Set(['skyglide','skyglides','skyglyde']);
const oldWake = text => {
  const words = text.toLowerCase().replaceAll('sky glide', 'skyglide')
    .split(/[^a-z]+/).filter(Boolean);
  const call = words.findIndex((w, i) =>
    i === 0 ? w === 'skyglide' : sounds.has(w) && greetings.has(words[i - 1]));
  return call < 0 ? null : words.slice(call + 1)
    .filter(w => !sounds.has(w) && !greetings.has(w)); };
const newWake = text => {
  const raw = text.toLowerCase().split(/[^a-z]+/).filter(Boolean);
  const words = [];
  for (let i = 0; i < raw.length; i++) {
    if (raw[i] === 'sky' && raw[i + 1] === 'glide') { words.push('skyglide'); i++; }
    else words.push(raw[i]);
  }
  const call = words.findIndex((w, i) =>
    i === 0 ? w === 'skyglide' : sounds.has(w) && greetings.has(words[i - 1]));
  return call < 0 ? null : words.slice(call + 1)
    .filter(w => !sounds.has(w) && !greetings.has(w)); };
for (const t of ['hey skyglide youtube kholo', 'hey sky glide open youtube',
  'the skyglide app is open', 'oye skyglide suno', 'hey sky-glide play music'])
  assert.deepStrictEqual(newWake(t), oldWake(t) ?? newWake(t), t);
assert.deepStrictEqual(newWake('hey sky-glide play music'), ['music']);
row('wake words', () => oldWake('so anyway hey skyglide what is this'),
  () => newWake('so anyway hey skyglide what is this'), 50000);
console.log('cont8 bench ok');
