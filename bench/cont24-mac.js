// Cont24 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Update.isNewer: whole-string dot split (beta.1 = core 1.8.2.1)
//    vs core+prerelease semver order.
// 2) Files.flat: two replaceAll scans (tab/control/bidi survived)
//    vs one pass over every row forger.
// 3) Files.find Library skip: contains scan per path vs ~/Library
//    prefix; nested project Library no longer skipped.
// 4) OmniParser dedupe: re-lowercase kept labels per candidate vs
//    lowercased once.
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

function newerOld(tag, version) {
  const parts = s => s.replace(/^v/i, '').split('.')
    .map(p => Math.min(parseInt(p.match(/^\d*/)[0]) || 0, 999999));
  const [a, b] = [parts(tag), parts(version)];
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    if ((a[i] || 0) !== (b[i] || 0)) return (a[i] || 0) > (b[i] || 0);
  }
  const pre = s => s.split('+')[0].includes('-');
  return pre(version) && !pre(tag);
}
function newerNew(tag, version) {
  const split = s => {
    const noBuild = s.replace(/^v/i, '').split('+')[0];
    const dash = noBuild.indexOf('-');
    const core = (dash < 0 ? noBuild : noBuild.slice(0, dash)).split('.')
      .map(p => Math.min(parseInt(p.match(/^\d*/)[0]) || 0, 999999));
    const pre = dash < 0 ? [] : noBuild.slice(dash + 1).split('.');
    return { core, pre };
  };
  const [a, b] = [split(tag), split(version)];
  for (let i = 0; i < Math.max(a.core.length, b.core.length); i++) {
    if ((a.core[i] || 0) !== (b.core[i] || 0)) {
      return (a.core[i] || 0) > (b.core[i] || 0);
    }
  }
  if (!a.pre.length || !b.pre.length) return !a.pre.length && !!b.pre.length;
  for (let i = 0; i < Math.max(a.pre.length, b.pre.length); i++) {
    if (i >= a.pre.length) return false;
    if (i >= b.pre.length) return true;
    const [x, y] = [a.pre[i], b.pre[i]];
    if (x === y) continue;
    const [xn, yn] = [/^\d+$/.test(x), /^\d+$/.test(y)];
    if (xn && yn) {
      const [xs, ys] = [x.replace(/^0+/, ''), y.replace(/^0+/, '')];
      return xs.length !== ys.length ? xs.length > ys.length : xs > ys;
    }
    if (xn) return false;
    if (yn) return true;
    return x > y;
  }
  return false;
}
assert.strictEqual(newerOld('v1.8.2-beta.1', '1.8.2'), true); // old: wrong
assert.strictEqual(newerNew('v1.8.2-beta.1', '1.8.2'), false);
assert.strictEqual(newerOld('v1.8.2', '1.8.2-beta.1'), false); // old: never offered
assert.strictEqual(newerNew('v1.8.2', '1.8.2-beta.1'), true);
assert.strictEqual(newerNew('v1.8.2-beta.2', '1.8.2-beta.1'), true);
assert.strictEqual(newerNew('v1.8.2-beta', '1.8.2-alpha.9'), true);
assert.strictEqual(newerNew('v1.8.2-1', '1.8.2-alpha'), false);
assert.strictEqual(newerNew('v1.8.3-beta.1', '1.8.2'), true);
row('isNewer', () => newerOld('v1.8.2-beta.1', '1.8.2'),
  () => newerNew('v1.8.2-beta.1', '1.8.2'), 200000);

const flatOld = s => s.slice(0, 500).replaceAll('\n', '␤').replaceAll('\r', '␤');
const forger = /[\x00-\x1f\x7f\u2028-\u202e\u2066-\u2069]/;
const flatNew = s => {
  const head = s.slice(0, 500);
  if (!forger.test(head)) return head; // clean names return as-is
  return [...head].map(c => forger.test(c) ? '␤' : c).join('');
};
assert.strictEqual(flatOld('a\tb'), 'a\tb'); // old: tab survived
assert.strictEqual(flatNew('a\tb\u202ec'), 'a␤b␤c');
assert.strictEqual(flatNew('a\nb\rc'), 'a␤b␤c');
row('flat 200 chars', () => flatOld('x'.repeat(200)),
  () => flatNew('x'.repeat(200)), 200000);

const lib = '/Users/test/Library';
const paths = Array.from({ length: 500 }, (_, i) =>
  `/Users/test/Documents/project-${i}/Sources/Library/File${i}.swift`);
const skipOld = () => paths.filter(p =>
  p.slice(17) === 'Library' || p.includes('/Library/')).length;
const skipNew = () => paths.filter(p =>
  p === lib || p.startsWith(lib + '/')).length;
assert.strictEqual(skipOld(), 500); // old: project Library skipped
assert.strictEqual(skipNew(), 0);
row('library skip 500 paths', skipOld, skipNew, 20000);

const kept = Array.from({ length: 60 }, (_, i) =>
  ({ label: `Icon Number ${i}`, x: i * 10, y: i * 10 }));
const cand = { label: 'icon number 59', x: 590, y: 590 };
const dedupeOld = () => kept.some(k =>
  k.label.toLowerCase() === cand.label.toLowerCase()
  && Math.abs(k.x - cand.x) <= 6 && Math.abs(k.y - cand.y) <= 6);
const keptLower = kept.map(k => k.label.toLowerCase());
const candLower = cand.label.toLowerCase();
const dedupeNew = () => kept.some((k, i) =>
  keptLower[i] === candLower
  && Math.abs(k.x - cand.x) <= 6 && Math.abs(k.y - cand.y) <= 6);
assert.strictEqual(dedupeOld(), true);
assert.strictEqual(dedupeNew(), true);
row('omni dedupe 60 kept', dedupeOld, dedupeNew, 200000);

console.log('cont24 bench ok');
