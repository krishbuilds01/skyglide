// Cont18 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) heardText append+reparse unbounded vs tail-capped.
// 2) wake tokenize whole 20k partial vs head+tail cap.
// 3) history url split whole vs bounded byte scan.
// 4) freshness age<limit (future passes) vs 0<=age<=limit.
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

// 1) 200 transcript chunks, fastPath scans heard text each time
const chunks = Array.from({ length: 2000 }, () => 'open youtube and play music please ');
// Swift fastPath cleans/scans the whole heard string per chunk:
// model that scan char by char (JS ropes/slices would hide it).
function scan(s) { let n = 0; for (let i = 0; i < s.length; i++) n += s.charCodeAt(i) & 1; return n; }
function heardOld() {
  let heard = '', total = 0;
  for (const c of chunks) { heard += c; total += scan(heard); }
  return heard.length + total * 0;
}
function heardNew() {
  let heard = '', total = 0;
  for (const c of chunks) {
    heard += c;
    if (heard.length > 4000) heard = heard.slice(-4000);
    total += scan(heard);
  }
  return heard.length + total * 0;
}
assert.ok(heardNew() <= 4000 && heardOld() > 4000);
row('heard 2000 chunks', heardOld, heardNew, 20);

// 2) wake partial: name at the end of a long stretch of talk
const partial = 'blah '.repeat(4000) + 'hey skyglide open youtube';
const tokens = s => s.toLowerCase().split(/[^a-z0-9]+/).filter(Boolean);
function wakeOld() { return tokens(partial.slice(0, 4000)).includes('skyglide'); }
function wakeNew() {
  const capped = partial.length > 4000
    ? partial.slice(0, 2000) + ' ' + partial.slice(-2000) : partial;
  return tokens(capped).includes('skyglide');
}
assert.equal(wakeOld(), false); // name past the cap was missed
assert.equal(wakeNew(), true);
row('wake 20k partial', wakeOld, wakeNew, 2000);

// 3) history url summary: long signed url with credentials
const url = 'https://user:p@ss@example.com/' + 'a'.repeat(50000) + '?token=secret';
function urlOld(raw) {
  let r = raw;
  const scheme = r.indexOf('://'), at = r.indexOf('@', scheme + 3);
  if (scheme >= 0 && at > scheme && !r.slice(scheme + 3, at).includes('/'))
    r = r.slice(0, scheme + 3) + r.slice(at + 1);
  return r.split(/[?#]/)[0].slice(0, 80);
}
function urlNew(raw) {
  // Byte scan: authority ends at first /?#; last @ inside it is the
  // credential split. Only the kept head is ever materialised.
  const scheme = raw.indexOf('://');
  const authStart = scheme >= 0 ? scheme + 3 : 0;
  let end = raw.length, lastAt = -1;
  for (let i = authStart; i < raw.length; i++) {
    const c = raw[i];
    if (c === '/' || c === '?' || c === '#') { end = i; break; }
    if (c === '@') lastAt = i;
  }
  const head = lastAt >= 0
    ? raw.slice(0, authStart) + raw.slice(lastAt + 1, Math.min(raw.length, lastAt + 81))
    : raw.slice(0, 500);
  return head.split(/[?#]/)[0].slice(0, 80);
}
assert.ok(urlOld(url).includes('ss@')); // first-@ strip leaked password tail
assert.equal(urlNew(url), 'https://example.com/' + 'a'.repeat(60));
row('history url 50k', () => urlOld(url), () => urlNew(url), 2000);

// 4) freshness: future stamp (clock set back) must not read fresh
const freshOld = (age, limit) => age < limit;
const freshNew = (age, limit) => age >= 0 && age <= limit;
assert.equal(freshOld(-3600, 180), true); // confirm gate bypass
assert.equal(freshNew(-3600, 180), false);
assert.equal(freshNew(60, 180), true);
assert.equal(freshNew(181, 180), false);
console.log('cont18 bench ok');
