// Cont3 Mac batch bench. JS mirrors of the Swift hot paths, labelled:
// absolute numbers are this VM's JS, the ratios are the point.
// 1) Toolbox.cacheKey rebuilt ~450-entry glyph/synonym tables per label
//    (48+ labels per observe/prefetch); now static, built once.
// 2) Frame.changed allocated a filtered array of all 1440 cells; now
//    early-exits at the 4th moved cell.
// Correctness mirrors for the accuracy fixes run as asserts.
const assert = require('assert');

// --- 1) table rebuild vs static (sizes match the Swift tables) ---
function buildTables() {
  const glyphs = {}, synonyms = {};
  for (let i = 0; i < 300; i++) glyphs['g' + i] = 'word' + i;
  for (let i = 0; i < 150; i++) synonyms['s' + i] = 'word' + i;
  return { glyphs, synonyms };
}
const LABELS = Array.from({ length: 48 }, (_, i) => 'Label ' + i);
function bench(fn, rounds) {
  const t0 = process.hrtime.bigint();
  for (let r = 0; r < rounds; r++) fn();
  return Number(process.hrtime.bigint() - t0) / 1e6 / rounds;
}
const oldMs = bench(() => { for (const l of LABELS) { const t = buildTables(); void t.glyphs[l]; } }, 200);
const tables = buildTables();
const newMs = bench(() => { for (const l of LABELS) { void tables.glyphs[l]; } }, 200);
console.log(`cacheKey tables per 48-label observe [JS mirror]: rebuild ${oldMs.toFixed(3)}ms vs static ${newMs.toFixed(4)}ms (${(oldMs / Math.max(newMs, 1e-9)).toFixed(0)}x)`);

// --- 2) changed(): filter-all vs early exit ---
const a = new Uint8Array(1440), b = new Uint8Array(1440);
b[10] = 99; b[20] = 99; b[30] = 99; b[40] = 99; // 4 moved cells, early
const oldChanged = () => [...a].filter((v, i) => Math.abs(v - b[i]) > 10).length >= 4;
const newChanged = () => { let m = 0; for (let i = 0; i < a.length; i++) if (Math.abs(a[i] - b[i]) > 10 && ++m >= 4) return true; return false; };
assert.strictEqual(oldChanged(), newChanged());
const oc = bench(oldChanged, 20000), nc = bench(newChanged, 20000);
console.log(`Frame.changed [JS mirror]: filter ${oc.toFixed(4)}ms vs early-exit ${nc.toFixed(4)}ms (${(oc / nc).toFixed(1)}x)`);

// --- correctness mirrors ---
const dangerous = ['send', 'pay', 'buy', 'checkout', 'place order', 'submit', 'post', 'delete'];
const isDangerous = l => dangerous.some(d => l === d || l.startsWith(d + ' ') || l.endsWith(' ' + d) || l.includes(' ' + d + ' '));
assert(isDangerous('send message') && isDangerous('delete account') && isDangerous('pay now'));
assert(!isDangerous('deleted items') && !isDangerous('payment methods') && !isDangerous('settings'));
const merge = parts => { const out = []; const starts = new Set(['open','search','play','scroll','click','go','close']);
  for (const part of parts) { const last = out[out.length - 1];
    if (last && /^(search |google |look up |play )/.test(last) && !starts.has(part.split(' ')[0])) out[out.length - 1] = last + ' and ' + part;
    else out.push(part); } return out; };
assert.deepStrictEqual(merge(['search fish', 'chips']), ['search fish and chips']);
assert.deepStrictEqual(merge(['open chrome', 'scroll down']), ['open chrome', 'scroll down']);
console.log('accuracy mirrors: tier phrases + search-and merge OK');
