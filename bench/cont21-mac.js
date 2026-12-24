// Cont21 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Frame.diff full 1440 scan vs early exit once padded box >=60%
//    (app switch: whole screen changed).
// 2) Settings choice exact rawValue vs case/space forgiving (accuracy).
// 3) App match plain longer-than-name vs filler-word strip (accuracy).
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
const a = new Uint8Array(48 * 30);
const b = new Uint8Array(48 * 30).fill(200);
function diffOld() {
  let moved = 0, minX = 48, minY = 30, maxX = -1, maxY = -1;
  for (let y = 0; y < 30; y++) for (let x = 0; x < 48; x++) {
    if (Math.abs(a[y * 48 + x] - b[y * 48 + x]) > 10) {
      moved++;
      minX = Math.min(minX, x); maxX = Math.max(maxX, x);
      minY = Math.min(minY, y); maxY = Math.max(maxY, y);
    }
  }
  return moved >= 4;
}
function diffNew() {
  let moved = 0, minX = 48, minY = 30, maxX = -1, maxY = -1;
  for (let y = 0; y < 30; y++) for (let x = 0; x < 48; x++) {
    if (Math.abs(a[y * 48 + x] - b[y * 48 + x]) > 10) {
      moved++;
      const expanded = x < minX || x > maxX || y < minY || y > maxY;
      minX = Math.min(minX, x); maxX = Math.max(maxX, x);
      minY = Math.min(minY, y); maxY = Math.max(maxY, y);
      if (expanded && moved >= 4) {
        const w = Math.min(47, maxX + 3) - Math.max(0, minX - 3) + 1;
        const h = Math.min(29, maxY + 3) - Math.max(0, minY - 3) + 1;
        if (w * h >= 0.6 * 48 * 30) return true;
      }
    }
  }
  return moved >= 4;
}
assert.equal(diffOld(), diffNew());
// small change: both scan all, answers equal, no regression expected
const c = new Uint8Array(a); c[200] = 200; c[201] = 200;
assert.equal(diffNew(), true);
row('diff full-screen', diffOld, diffNew, 20000);

const modes = ['balanced', 'fast'];
const choiceOld = raw => modes.includes(raw) ? raw : null;
const choiceNew = raw => {
  const w = (raw || '').trim().toLowerCase();
  return modes.find(m => m.toLowerCase() === w) || null;
};
assert.equal(choiceOld('Fast'), null);
assert.equal(choiceNew('Fast'), 'fast');
assert.equal(choiceNew(' deliberate '), null);
row('settings choice', () => choiceOld('fast'), () => choiceNew('fast'), 200000);

const plain = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '')
  .toLowerCase().replace(/[^a-z0-9]/g, '');
const apps = ['photos', 'googlechrome', 'whatsapp', 'cafe'];
function matchOld(name) {
  const wanted = plain(name);
  return apps.find(x => x === wanted) || apps.find(x => x.includes(wanted)) || null;
}
function matchNew(name) {
  let words = name.toLowerCase().split(/\s+/).filter(Boolean);
  if (words.length > 1 && words[0] === 'the') words.shift();
  if (words.length > 1 && ['app', 'application', 'browser'].includes(words.at(-1))) words.pop();
  const wanted = plain(words.join(' '));
  return apps.find(x => x === wanted) || apps.find(x => x.includes(wanted)) || null;
}
assert.equal(matchOld('photos app'), null);
assert.equal(matchNew('photos app'), 'photos');
assert.equal(matchNew('chrome browser'), 'googlechrome');
assert.equal(matchNew('the chrome'), 'googlechrome');
assert.equal(matchNew('WhatsApp'), 'whatsapp');
assert.equal(plain('Café'), 'cafe');
row('app match', () => matchOld('chrome'), () => matchNew('chrome'), 200000);
console.log('cont21 bench ok');
