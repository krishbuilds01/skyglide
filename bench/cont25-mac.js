// Cont25 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Settings.choice: trim+lowercase whole corrupt defaults string
//    (speedMode getter, per capture) vs cap-64 first.
// 2) Toolbox.flagValue: trim+lowercase whole book string vs length gate.
// 3) Toolbox.type cap: count whole book vs prefix(10001).
// 4) Computer.match: ".app" strip before trim missed " Chrome.app "
//    (accuracy row, ~1.0x expected).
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

const book = 'x'.repeat(200000);
const choiceOld = raw => raw.trim().toLowerCase();
const choiceNew = raw => raw.slice(0, 64).trim().toLowerCase();
assert.strictEqual(choiceNew(' Fast '), 'fast');
row('choice corrupt defaults', () => choiceOld(book), () => choiceNew(book), 200);

const flags = ['true', 'yes', '1', 'on', 'y'];
const flagOld = t => flags.includes(t.trim().toLowerCase());
const flagNew = t => t.length <= 16 && flags.includes(t.trim().toLowerCase());
assert.strictEqual(flagNew(' true '), true);
assert.strictEqual(flagNew(book), false);
row('flagValue book string', () => flagOld(book), () => flagNew(book), 200);

const typeOld = t => [...t].length <= 10000;
const typeNew = t => [...t.slice(0, 10001)].length <= 10000;
assert.strictEqual(typeNew('hello'), true);
assert.strictEqual(typeNew(book), false);
row('type cap count', () => typeOld(book), () => typeNew(book), 50);

function matchOld(name) {
  const capped = name.slice(0, 200);
  const base = capped.toLowerCase().endsWith('.app') ? capped.slice(0, -4) : capped;
  return base.toLowerCase().replace(/[^a-z0-9]/g, '');
}
function matchNew(name) {
  const capped = name.slice(0, 200).trim();
  const base = capped.toLowerCase().endsWith('.app') ? capped.slice(0, -4) : capped;
  return base.toLowerCase().replace(/[^a-z0-9]/g, '');
}
assert.strictEqual(matchOld(' Google Chrome.app '), 'googlechromeapp');
assert.strictEqual(matchNew(' Google Chrome.app '), 'googlechrome');
row('match trim', () => matchOld(' Google Chrome.app '),
  () => matchNew(' Google Chrome.app '), 20000);

console.log('cont25 ok');
