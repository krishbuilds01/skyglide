// Cont28 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) confirmMessage: utf8>2000 head+tail duplicated 600 emoji.
// 2) Routines.key: prefix(500)+split vs one pass to 80.
// 3) readingSeconds: whitespace flood scanned whole vs scan cap.
// 4) captionText: suffix-first lost caption behind trailing flood.
// 5) cleanedKey: prefix(4096)+filter vs trim-first (accuracy).
// 6) nearest embedding input: whole 4k routine vs 500 cap proxy.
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
const chars = s => [...s];
const prefix = (s, n) => chars(s).slice(0, n).join('');
const suffix = (s, n) => chars(s).slice(-n).join('');

// confirmMessage old: 600 emoji = 2400 utf8 bytes, head/tail overlap.
function confirmOld(m) {
  if (Buffer.byteLength(m) > 2000) {
    return prefix(prefix(m, 700).trim(), 600) + ' … ' +
      suffix(suffix(m, 400).trim(), 280);
  }
  const t = m.trim();
  return chars(t).length > 900
    ? prefix(t, 600) + ' … ' + suffix(t, 280) : t;
}
function confirmNew(m) {
  if (Buffer.byteLength(m) > 4400 && chars(m.slice(0, 20000)).length > 1100) {
    const head = prefix(m, 700).trim(), tail = suffix(m, 400).trim();
    if (!head) return '… ' + suffix(tail, 280);
    if (!tail) return prefix(head, 600) + ' …';
    return prefix(head, 600) + ' … ' + suffix(tail, 280);
  }
  const t = m.trim();
  return chars(t).length > 900
    ? prefix(t, 600) + ' … ' + suffix(t, 280) : t;
}
const emoji = '😀'.repeat(600);
assert.notStrictEqual(confirmOld(emoji), emoji); // the bug
assert.strictEqual(confirmNew(emoji), emoji);
const longMsg = 'a'.repeat(700) + 'b'.repeat(700);
assert.strictEqual(confirmOld(longMsg), confirmNew(longMsg));
row('confirmMessage 1400 chars', () => confirmOld(longMsg),
  () => confirmNew(longMsg), 20000);

// Routines.key old: prefix(500) then split/join/lower.
const keyOld = name => prefix(name.slice(0, 500).split(/\s+/)
  .filter(Boolean).join(' '), 80).toLowerCase();
function keyNew(name) {
  let out = '', space = true, scanned = 0, len = 0;
  for (const ch of name) {
    if (++scanned > 100000 && !out) break;
    if (/\s/.test(ch)) { if (!space) { out += ' '; space = true; len++; } }
    else { out += ch; space = false; if (++len >= 80) break; }
  }
  return prefix(out.replace(/ $/, '').toLowerCase(), 80);
}
assert.strictEqual(keyOld(' '.repeat(600) + 'Morning Setup'), '');
assert.strictEqual(keyNew(' '.repeat(600) + 'Morning Setup'),
  'morning setup');
assert.strictEqual(keyOld('morning' + ' '.repeat(1000) + 'setup'),
  'morning'); // collision
assert.strictEqual(keyNew('morning' + ' '.repeat(1000) + 'setup'),
  'morning setup');
const longName = 'morning setup '.repeat(400);
assert.strictEqual(keyOld(longName), keyNew(longName));
row('routines.key 5600 chars', () => keyOld(longName),
  () => keyNew(longName), 20000);

// readingSeconds old: whitespace never hits word/char caps.
function readingOld(text) {
  let words = 0, count = 0, inWord = false;
  for (const ch of text) {
    if (/\s/.test(ch)) { inWord = false; continue; }
    count++;
    if (!inWord) { words++; inWord = true; }
    if (words >= 29 || count >= 174) return 11;
  }
  return Math.min(11, Math.max(2.5,
    1.4 + Math.max(words, Math.floor(count / 6)) * 0.34));
}
function readingNew(text) {
  let words = 0, count = 0, inWord = false, scanned = 0;
  for (const ch of text) {
    if (++scanned > 20000) break;
    if (/\s/.test(ch)) { inWord = false; continue; }
    count++;
    if (!inWord) { words++; inWord = true; }
    if (words >= 29 || count >= 174) return 11;
  }
  return Math.min(11, Math.max(2.5,
    1.4 + Math.max(words, Math.floor(count / 6)) * 0.34));
}
const flood = ' '.repeat(100000);
assert.strictEqual(readingOld(flood), 2.5);
assert.strictEqual(readingNew(flood), 2.5);
row('readingSeconds 100k spaces', () => readingOld(flood),
  () => readingNew(flood), 2000);

// captionText old: suffix(1200) then trim.
const captionOld = t => suffix(t, 1200).trim();
function captionNew(t) {
  const tail = t.slice(-1200).trim();
  if (tail || t.length <= 1200) return tail;
  let end = t.length, scanned = 0;
  while (end > 0 && scanned < 50000 && /\s/.test(t[end - 1])) {
    end--; scanned++;
  }
  return t.slice(0, end).slice(-1200).trim(); // ASCII mirror
}
assert.strictEqual(captionOld('Done' + ' '.repeat(2000)), '');
assert.strictEqual(captionNew('Done' + ' '.repeat(2000)), 'Done');
row('captionText trailing flood',
  () => captionOld('Done' + ' '.repeat(2000)),
  () => captionNew('Done' + ' '.repeat(2000)), 20000);

// cleanedKey old: prefix(4096) then strip whitespace.
const cleanOld = k => k.slice(0, 4096).replace(/\s/g, '');
const cleanNew = k => k.replace(/^\s+/, '').slice(0, 4096)
  .trim().replace(/\s/g, '');
assert.strictEqual(cleanOld(' '.repeat(5000) + 'AIzaTest'), '');
assert.strictEqual(cleanNew(' '.repeat(5000) + 'AIzaTest'), 'AIzaTest');
row('cleanedKey leading flood (accuracy)',
  () => cleanOld(' '.repeat(5000) + 'AIzaTest'),
  () => cleanNew(' '.repeat(5000) + 'AIzaTest'), 20000);

// nearest embedding input proxy: concat+slice whole routine vs cap.
const routine = 'open mail and '.repeat(300); // 4200 chars
const embedOld = () => ('morning. ' + routine).split(' ').length;
const embedNew = () => ('morning. ' + routine).slice(0, 500)
  .split(' ').length;
assert.ok(embedOld() > embedNew() * 4);
row('embedding input build', embedOld, embedNew, 20000);

console.log('cont28 bench ok');
