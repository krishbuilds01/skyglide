// Cont13 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Overlay.readingSeconds split+count whole reply vs capped scan.
// 2) classify token scan measured 0.4x in JS — NOT shipped, Set stays.
// 3) Wake wordsAfterCall rest semantics (digits/later words kept).
// 4) Update check per panel open vs 6h cache (fetch count).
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

// 1) readingSeconds on a long streamed reply (cap is 11s either way)
const reply = Array.from({length: 400}, (_, i) => 'word' + i).join(' ');
const oldRead = text => {
  const words = text.split(/\s+/).filter(Boolean).length;
  const units = Math.max(words, [...text].length / 6);
  return Math.min(11, Math.max(2.5, 1.4 + units * 0.34));
};
const newRead = text => {
  let words = 0, chars = 0, inWord = false;
  for (const ch of text) {
    chars++;
    if (/\s/.test(ch)) inWord = false;
    else if (!inWord) { words++; inWord = true; }
    if (words >= 29 || chars >= 174) return 11;
  }
  const units = Math.max(words, chars / 6);
  return Math.min(11, Math.max(2.5, 1.4 + units * 0.34));
};
for (const t of ['', 'hi', 'one two three', 'x'.repeat(100), 'x'.repeat(200), reply])
  assert.strictEqual(oldRead(t), newRead(t), JSON.stringify(t.slice(0, 20)));
row('readingSeconds long reply', () => oldRead(reply), () => newRead(reply), 20000);

// 2) classify codes: Set of every number token vs early token scan
const detail = 'error 1500 tokens used, quota 4290, retry 5030 later please';
const oldCodes = text => {
  const codes = new Set(text.split(/[^0-9]+/).filter(Boolean));
  return codes.has('429') || codes.has('503') || codes.has('500');
};
const newCodes = text => {
  let token = '';
  for (const ch of text + ' ') {
    if (ch >= '0' && ch <= '9') token += ch;
    else { if (token === '429' || token === '503' || token === '500') return true; token = ''; }
  }
  return false;
};
for (const t of [detail, 'code 429 quota', 'x503', '1500 tokens', ''])
  assert.strictEqual(oldCodes(t), newCodes(t), t);
console.log('classify codes: token scan not faster, keeping Set');

// 3) wake rest: old filtered greetings anywhere + dropped digits
const GREET = new Set(['hey','hi','hello','ok','okay','he','hay','oh','are','arre','arey','play','oye','suno','suniye','please']);
const LIKE = new Set(['skyglide','skyglides','skyglyde']);
function tokens(text, digits) {
  const raw = text.toLowerCase().split(digits ? /[^a-z0-9]+/ : /[^a-z]+/).filter(Boolean);
  const words = [];
  for (let i = 0; i < raw.length; i++) {
    if (raw[i] === 'sky' && raw[i + 1] === 'glide') { words.push('skyglide'); i++; }
    else words.push(raw[i]);
  }
  return words;
}
function oldWake(text) {
  const words = tokens(text, false);
  const call = words.findIndex((w, i) => i === 0 ? w === 'skyglide' : LIKE.has(w) && GREET.has(words[i - 1]));
  if (call < 0) return null;
  return words.slice(call + 1).filter(w => !LIKE.has(w) && !GREET.has(w));
}
function newWake(text) {
  const words = tokens(text, true);
  const call = words.findIndex((w, i) => i === 0 ? w === 'skyglide' : LIKE.has(w) && GREET.has(words[i - 1]));
  if (call < 0) return null;
  let start = call + 1;
  while (start < words.length && (LIKE.has(words[start]) || GREET.has(words[start]) || words[start] === 's')) start++;
  return words.slice(start);
}
assert.deepStrictEqual(oldWake('hey skyglide 5'), []);           // digit request lost
assert.deepStrictEqual(newWake('hey skyglide 5'), ['5']);
assert.deepStrictEqual(oldWake('hey skyglide say please'), ['say']);
assert.deepStrictEqual(newWake('hey skyglide say please'), ['say', 'please']);
assert.deepStrictEqual(newWake("skyglide's open safari"), ['open', 'safari']);
assert.deepStrictEqual(newWake('hey skyglide hey skyglide'), []);
assert.deepStrictEqual(newWake('hey sky-glide play music'), ['music']);
assert.deepStrictEqual(newWake('the sky glide app is open'), null);
console.log('wake rest semantics ok');

// 4) update check: HEAD per panel open vs cached 6h
let fetches = 0;
const oldCheck = () => { fetches++; return 'v1.9.0'; };
let cachedAt = -Infinity, cachedTag = null;
const newCheck = now => {
  if (cachedTag && now - cachedAt < 6 * 3600e3) return cachedTag;
  fetches++; cachedAt = now; cachedTag = 'v1.9.0'; return cachedTag;
};
for (let i = 0; i < 20; i++) oldCheck();
const oldFetches = fetches; fetches = 0;
for (let i = 0; i < 20; i++) newCheck(i * 60e3);
console.log(`update checks 20 panel opens: ${oldFetches} fetches vs ${fetches} fetch`);
assert.strictEqual(fetches, 1);
console.log('cont13 bench ok');
