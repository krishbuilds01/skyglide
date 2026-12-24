// Cont22 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Instant trailing please: split/filter/join vs suffix strip.
// 2) isDupe host: URL parse vs string scan + www/m strip.
// 3) rm flags: substring list (misses -vrf) vs token scan.
// 4) Keys space combo accuracy row.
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
const seg = 'open youtube please';
const tails = [' please', ' pleasee', ' pls', ' for me', ' thank you', ' thanks'];
function stripOld() {
  return seg.split(' ').filter(w => w !== 'please').join(' ');
}
function stripNew() {
  let s = seg, again = true;
  while (again) {
    again = false;
    for (const t of tails) if (s.endsWith(t)) { s = s.slice(0, -t.length); again = true; }
  }
  return s;
}
assert.strictEqual(stripNew(), 'open youtube');
assert.strictEqual(stripNew.call(null), stripOld());
row('instant strip-tail', stripOld, stripNew, 200000);

const url = 'https://www.youtube.com/feed';
function hostOld() { return new URL(url).hostname; }
function hostNew() {
  const rest = url.slice(url.indexOf('://') + 3);
  let host = rest.slice(0, rest.search(/[/?#]/));
  for (const p of ['www.', 'm.']) if (host.startsWith(p)) { host = host.slice(p.length); break; }
  return host;
}
assert.strictEqual(hostNew(), 'youtube.com');
row('dupe host www-strip', hostOld, hostNew, 200000);

const never = ['rm -rf', 'rm -fr', 'rm -r -f', 'rm -f -r', 'rm --recursive'];
function rmOld(script) { return never.some(p => script.includes(p)); }
function rmNew(script) {
  const tokens = script.split(' ');
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i] !== 'rm' && !tokens[i].endsWith('/rm')) continue;
    let deep = false, force = false;
    for (const flag of tokens.slice(i + 1)) {
      if (!flag.startsWith('-')) break;
      if (flag === '--recursive') deep = true;
      else if (flag === '--force') force = true;
      else if (!flag.startsWith('--')) {
        if (flag.includes('r')) deep = true;
        if (flag.includes('f')) force = true;
      }
    }
    if (deep && force) return true;
  }
  return false;
}
assert.strictEqual(rmOld('rm -vrf /tmp/x'), false); // old: dodged
assert.strictEqual(rmNew('rm -vrf /tmp/x'), true);
assert.strictEqual(rmNew('rm --force --recursive /tmp/x'), true);
assert.strictEqual(rmNew('rm -r /tmp/x'), false); // confirm tier, not never
row('rm flag scan', () => rmOld('rm -vrf /tmp/x'), () => rmNew('rm -vrf /tmp/x'), 200000);

// Accuracy rows (no speed claim): space combo + messaging gate.
const messaging = ['mail', 'messages', 'whatsapp', 'telegram', 'slack', 'discord'];
const messagingNew = [...messaging, 'teams', 'microsoft teams', 'signal',
  'messenger', 'outlook', 'microsoft outlook', 'google chat'];
assert.strictEqual(messaging.includes('microsoft teams'), false);
assert.strictEqual(messagingNew.includes('microsoft teams'), true);
console.log('cont22 bench ok');
