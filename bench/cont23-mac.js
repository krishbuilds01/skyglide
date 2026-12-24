// Cont23 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) Tiers hotkey gate: five replacingOccurrences copies + exact
//    match (space combo dodged) vs one separator split.
// 2) Keys space combo: single-word key only vs modifier prefix +
//    rest joined ("cmd page down").
// 3) Domain validation + rm token scan accuracy rows.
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

function gateOld(raw) {
  const keys = raw.toLowerCase()
    .replaceAll(' ', '').replaceAll('command', 'cmd')
    .replaceAll('meta', 'cmd').replaceAll('super', 'cmd')
    .replaceAll('return', 'enter');
  const parts = new Set(keys.split('+'));
  return parts.has('enter') && (parts.has('cmd') || parts.has('ctrl'));
}
function gateNew(raw) {
  const parts = new Set(raw.toLowerCase().split(/[+ _\-\t]+/).filter(Boolean)
    .map(p => ({ command: 'cmd', meta: 'cmd', super: 'cmd', win: 'cmd',
      control: 'ctrl', return: 'enter', numpadenter: 'enter' }[p] || p)));
  return parts.has('enter') && (parts.has('cmd') || parts.has('ctrl'));
}
assert.strictEqual(gateOld('cmd shift enter'), false); // old: dodged
assert.strictEqual(gateNew('cmd shift enter'), true);
assert.strictEqual(gateNew('command-enter'), true);
assert.strictEqual(gateNew('cmd_enter'), true);
assert.strictEqual(gateNew('cmd+t'), false);
row('hotkey gate normalize', () => gateOld('cmd+shift+enter'),
  () => gateNew('cmd+shift+enter'), 200000);

const codes = { pagedown: 1, left: 1, t: 1 };
const aliases = { leftarrow: 'left' };
const mods = { cmd: 1, shift: 1, ctrl: 1 };
function keysOld(text) {
  const words = text.split(/[\s_]+/);
  const joined = words.join('');
  const spaceCombo = words.length > 1 && !codes[joined] && !aliases[joined]
    && words.slice(0, -1).every(w => mods[w]);
  return spaceCombo ? words : [text];
}
function keysNew(text) {
  if (text.includes('+')) return text.split('+');
  const words = [];
  for (const token of text.split(/[\s_]+/)) {
    if (token.length > 1 && !token.startsWith('-') && !token.endsWith('-')
      && !token.includes('--')) words.push(...token.split('-'));
    else words.push(token);
  }
  const joined = words.join('');
  if (codes[joined] || aliases[joined]) return [joined];
  for (let k = 1; k < words.length; k++) {
    const rest = words.slice(k).join('');
    if (words.slice(0, k).every(w => mods[w])
      && (codes[rest] || aliases[rest])) {
      return [...words.slice(0, k), rest];
    }
  }
  return words.slice(0, -1).every(w => mods[w]) ? words : [text];
}
assert.deepStrictEqual(keysOld('cmd page down'), ['cmd page down']); // unknown key
assert.deepStrictEqual(keysNew('cmd page down'), ['cmd', 'pagedown']);
assert.deepStrictEqual(keysNew('cmd-shift-t'), ['cmd', 'shift', 't']);
assert.deepStrictEqual(keysNew('cmd -'), ['cmd', '-']);
row('keys combo split (plus path)', () => keysOld('cmd+shift+t'),
  () => keysNew('cmd+shift+t'), 200000);

// Accuracy rows (no speed claim): domain + rm spellings.
function domainOK(host, port) {
  const labels = host.split('.');
  const ipv4 = labels.length === 4 && labels.every(l => /^\d+$/.test(l));
  return labels.every(l => !l.startsWith('-') && !l.endsWith('-'))
    && (!ipv4 || labels.every(l => Number(l) <= 255))
    && (port == null || (port >= 1 && port <= 65535));
}
assert.strictEqual(domainOK('999.999.999.999', null), false);
assert.strictEqual(domainOK('example.com', 99999), false);
assert.strictEqual(domainOK('-bad.com', null), false);
assert.strictEqual(domainOK('192.168.1.5', 8080), true);

function rmNever(script) {
  const tokens = script.split(' ');
  for (let i = 0; i < tokens.length; i++) {
    const token = tokens[i].replace(/^['"\\]+|['"\\]+$/g, '');
    if (token !== 'rm' && !token.endsWith('/rm')) continue;
    let deep = false, force = false;
    for (const flag of tokens.slice(i + 1)) {
      if (!flag.startsWith('-') || flag === '--') break;
      const long = n => flag === n || flag === n + '=true'
        || flag === n + '=yes' || flag === n + '=1';
      if (long('--recursive')) deep = true;
      else if (long('--force')) force = true;
      else if (!flag.startsWith('--')) {
        if (flag.includes('r')) deep = true;
        if (flag.includes('f')) force = true;
      }
    }
    if (deep && force) return true;
  }
  return false;
}
assert.strictEqual(rmNever('rm --recursive=true --force /tmp/x'), true);
assert.strictEqual(rmNever("'rm' -rf /tmp/x"), true);
assert.strictEqual(rmNever('rm -- -rf'), false);
assert.strictEqual(rmNever('rm --recursive=false --force /tmp/x'), false);
console.log('cont23 bench ok');
