// Cont16 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Endpoint.score trim+count whole partial vs tail-only scan.
// 2) Tiers script lower+split+join vs single-pass byte normalize.
// 3) Observation.chunk keeping a huge first line vs truncating to budget.
// 4) Programmatic.isJXA trim+lower whole script vs head-only check.
// 5) Overlay.confirmMessage grapheme-count whole vs utf8-length gate.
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

// 1) long partial, ending is all that matters
const partial = 'open chrome and search for '.repeat(400) + 'lofi beats now';
const dangling = new Set(['and', 'then', 'or', 'but', 'to', 'the']);
const complete = new Set(['now', 'please', 'done', 'it', 'that']);
function scoreOld(text) {
  const t = text.trim();
  if (!t) return 0;
  if (t.endsWith('...')) return 0.1;
  const graphemes = [...t].length; // Swift String.count walks graphemes
  const tail = graphemes > 64 ? t.slice(-64) : t;
  const last = tail.split(' ').pop();
  if (dangling.has(last)) return 0.1;
  if (complete.has(last)) return 0.85;
  if ('.!?'.includes(t[t.length - 1])) return 0.95;
  return t.split(' ').length <= 2 ? 0.55 : 0.7;
}
function scoreNew(text) {
  let end = text.length;
  while (end > 0 && /\s/.test(text[end - 1])) end--;
  if (!end) return 0;
  const tail = text.slice(Math.max(0, end - 64), end);
  if (tail.endsWith('...')) return 0.1;
  const last = tail.split(/\s+/).pop();
  if (dangling.has(last)) return 0.1;
  if (complete.has(last)) return 0.85;
  if ('.!?'.includes(text[end - 1])) return 0.95;
  return 0.7;
}
assert.equal(scoreOld(partial), scoreNew(partial));
assert.equal(scoreNew('open chrome and   '), 0.1);
assert.equal(scoreNew('scroll down now\n\n'), 0.85);
row('endpoint 11k partial', () => scoreOld(partial), () => scoreNew(partial), 2000);

// 2) script normalize
const script = 'tell application "Notes" to make new note with text "' +
  'word '.repeat(4000) + '"';
function normOld(s) { return s.toLowerCase().split(/\s+/).filter(Boolean).join(' '); }
function normNew(s) {
  let out = '', pendingSpace = false;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c === 32 || c === 9 || c === 10 || c === 13) { pendingSpace = out.length > 0; continue; }
    if (pendingSpace) { out += ' '; pendingSpace = false; }
    out += (c >= 65 && c <= 90) ? String.fromCharCode(c + 32) : s[i];
  }
  return out;
}
assert.equal(normOld(script), normNew(script));
assert.equal(normNew('do  shell\tSCRIPT'), 'do shell script');
row('script normalize 20k', () => normOld(script), () => normNew(script), 500);

// 3) chunk huge first line
const lines = ['Button ' + 'x'.repeat(50000), 'Button Save', 'StaticText hi'];
function chunkOld(ls, budget) {
  const kept = []; let used = 0;
  for (const line of ls) {
    if (used + line.length > budget && kept.length) continue;
    kept.push(line); used += line.length + 1;
  }
  return kept;
}
function chunkNew(ls, budget) {
  const kept = []; let used = 0;
  for (const line of ls) {
    if (used + line.length > budget) {
      if (!kept.length) kept.push(line.slice(0, budget));
      continue;
    }
    kept.push(line); used += line.length + 1;
  }
  return kept;
}
assert.ok(chunkOld(lines, 2600)[0].length > 2600);
assert.equal(chunkNew(lines, 2600)[0].length, 2600);
row('chunk huge line', () => chunkOld(lines, 2600), () => chunkNew(lines, 2600), 2000);

// 4) isJXA head only
const jxa = '  //JXA\n' + 'Application("Notes"); '.repeat(2000);
const isJxaOld = s => s.trim().toLowerCase().startsWith('//jxa');
function isJxaNew(s) {
  let i = 0;
  while (i < s.length && /\s/.test(s[i])) i++;
  return s.slice(i, i + 5).toLowerCase() === '//jxa';
}
assert.equal(isJxaOld(jxa), isJxaNew(jxa));
assert.equal(isJxaNew('tell application "Notes"'), false);
row('isJXA 44k script', () => isJxaOld(jxa), () => isJxaNew(jxa), 2000);

// 5) confirm gate: JS length is utf16 units, Swift utf8.count is stored;
// mirror is count-walk vs length-check on a long message.
const msg = 'Pay ₹500 to ' + 'x'.repeat(50000) + ' account ending 1234';
function confirmOld(m) {
  let count = 0; for (const _ of m) count++;
  return count > 2000 ? m.slice(0, 600) + ' … ' + m.slice(-280) : m;
}
function confirmNew(m) {
  return m.length > 2000 ? m.slice(0, 600) + ' … ' + m.slice(-280) : m;
}
assert.equal(confirmOld(msg), confirmNew(msg));
row('confirm 50k message', () => confirmOld(msg), () => confirmNew(msg), 2000);
console.log('cont16 bench ok');
