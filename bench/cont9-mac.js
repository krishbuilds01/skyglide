// Cont9 Mac batch bench. JS mirrors, labelled: ratios/counts are the point.
// 1) webURL regexes: compile-per-call vs precompiled (Swift NSRegularExpression
//    compile is the real cost; JS RegExp construction is the mirror proxy).
// 2) isBlocked: 27 prefix scans vs first-word set lookup.
// 4) Keys.parse: dict literal + 3 array passes vs static + one pass.
// 5) cacheKey fold: suffix array literal per word vs stem checks.
// 6) Computer.plain: lower+filter vs ASCII utf8 pass.
// 7) Observation chunk: bucket concat copy vs nested walk.
// 8) CDPDiff compress: build diff strings then discard vs count first.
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

// 1) webURL patterns on a spoken URL
const patterns = ['\\s+dot\\s+', '\\s+slash\\s+', '\\s*\\.\\s+', '\\s+\\.\\s*',
  '^[A-Za-z][A-Za-z0-9+.-]*:(?![0-9])', '^https?://',
  '^([0-9a-fA-F:.]+?)([/?#].*)?$', '^::1(:[0-9]+)?([/?#].*)?$',
  '^(localhost|127(\\.\\d+){1,3}|10(\\.\\d+){1,3})([:/?#]|$)',
  '^f[cd][0-9a-f]{2}:', '^fe[89ab][0-9a-f]:'];
const spoken = 'example dot com slash search';
const oldWeb = () => { let s = spoken;
  s = s.replace(new RegExp(patterns[0], 'gi'), '.')
       .replace(new RegExp(patterns[1], 'gi'), '/')
       .replace(new RegExp(patterns[2], 'g'), '.')
       .replace(new RegExp(patterns[3], 'g'), '.');
  for (let i = 4; i < patterns.length; i++) new RegExp(patterns[i], 'i').test(s);
  return s; };
const compiled = patterns.map((p, i) => new RegExp(p, i < 2 ? 'gi' : i < 4 ? 'g' : 'i'));
const newWeb = () => { let s = spoken;
  s = s.replace(compiled[0], '.').replace(compiled[1], '/')
       .replace(compiled[2], '.').replace(compiled[3], '.');
  for (let i = 4; i < compiled.length; i++) compiled[i].test(s);
  return s; };
assert.strictEqual(oldWeb(), newWeb());
assert.strictEqual(newWeb(), 'example.com/search');
row('webURL spoken', oldWeb, newWeb, 20000);

// 2) isBlocked
const blocked = ["don't", 'dont', 'do not', 'not', 'never', 'should', 'what',
  'why', 'how', 'when', 'where', 'who', 'is', 'are', 'did', 'stop', 'wait',
  'no', 'nope', 'mat', 'nahi', 'na', 'kya', 'kyun', 'kaise', 'kab', 'kaun'];
const prefixes = blocked.map(w => w + ' ');
const oldBlocked = seg => blocked.includes(seg) || prefixes.some(p => seg.startsWith(p));
const firstSet = new Set(blocked.filter(w => !w.includes(' ')));
const newBlocked = seg => {
  if (seg === 'do not' || seg.startsWith('do not ')) return true;
  const i = seg.indexOf(' ');
  return firstSet.has(i < 0 ? seg : seg.slice(0, i));
};
for (const seg of ['open youtube', "don't scroll", 'do not open', 'do it',
  'nothing here', 'kya kholo', 'not now', 'notebook open', 'na karo', 'stop'])
  assert.strictEqual(oldBlocked(seg), newBlocked(seg), seg);
row('isBlocked', () => oldBlocked('open youtube and scroll down'),
  () => newBlocked('open youtube and scroll down'), 100000);

// 3) Keys.parse passes
const SYMBOLS = { underscore: '_', tilde: '~', pipe: '|', colon: ':',
  quote: '"', less: '<', greater: '>', question: '?', at: '@', hash: '#',
  dollar: '$', percent: '%', caret: '^', ampersand: '&', asterisk: '*',
  star: '*', dot: '.', hyphen: '-', dash: '-' };
const SHIFTED = { '!': '1', '@': '2', '#': '3', '$': '4', '%': '5', '^': '6',
  '&': '7', '*': '8', '(': '9', ')': '0', '_': '-', '+': '=', '{': '[',
  '}': ']', '|': '\\', ':': ';', '"': "'", '<': ',', '>': '.', '?': '/',
  '~': '`' };
const oldKeys = text => {
  let names = text.toLowerCase().split('+').filter(Boolean)
    .map(n => n.length === 1 ? n : n.replaceAll(' ', '').replaceAll('_', ''));
  if (text === '+' || text.endsWith('++')) names.push('plus');
  const symbolNames = { ...SYMBOLS };
  names = names.map(n => symbolNames[n] ?? n);
  return names.flatMap(n => n === 'plus' ? ['shift', '=']
    : n.length === 1 && SHIFTED[n] ? ['shift', SHIFTED[n]] : [n]);
};
const newKeys = text => {
  const names = [];
  for (const raw of text.toLowerCase().split('+').filter(Boolean)) {
    let name = raw.length === 1 ? raw
      : raw.replaceAll(' ', '').replaceAll('_', '');
    name = SYMBOLS[name] ?? name;
    if (name === 'plus') names.push('shift', '=');
    else if (name.length === 1 && SHIFTED[name]) names.push('shift', SHIFTED[name]);
    else names.push(name);
  }
  if (text === '+' || text.endsWith('++')) names.push('shift', '=');
  return names;
};
for (const t of ['cmd+shift+t', 'cmd+underscore', 'cmd++', '+', 'cmd+plus', 'enter'])
  assert.deepStrictEqual(oldKeys(t), newKeys(t), t);
row('keys parse', () => oldKeys('cmd+shift+t'), () => newKeys('cmd+shift+t'), 50000);

// 5) plural fold
const keep = new Set(['news', 'plus', 'yes', 'this', 'status', 'likes']);
const oldFold = t => {
  if (t.length <= 3 || keep.has(t) || t.endsWith('ss') || t.endsWith('us')
      || t.endsWith('is')) return t;
  if (['sses', 'xes', 'zes', 'ches', 'shes'].some(s => t.endsWith(s)))
    return t.slice(0, -2);
  return t.endsWith('s') ? t.slice(0, -1) : t;
};
const newFold = t => {
  if (t.length <= 3 || keep.has(t) || t.endsWith('ss') || t.endsWith('us')
      || t.endsWith('is')) return t;
  if (t.endsWith('es')) {
    const stem = t.slice(0, -2);
    if (stem.endsWith('ss') || stem.endsWith('x') || stem.endsWith('z')
        || stem.endsWith('ch') || stem.endsWith('sh')) return stem;
  }
  return t.endsWith('s') ? t.slice(0, -1) : t;
};
for (const w of ['classes', 'boxes', 'watches', 'wishes', 'buzzes', 'cases',
  'houses', 'downloads', 'settings', 'news', 'status', 'tabs', 'axes'])
  assert.strictEqual(oldFold(w), newFold(w), w);
row('plural fold', () => oldFold('downloads'), () => newFold('downloads'), 100000);

// 6) plain
const oldPlain = name => name.toLowerCase().split('')
  .filter(c => /[a-z0-9]/.test(c)).join('');
const newPlain = name => {
  let out = '';
  for (let i = 0; i < name.length; i++) {
    const b = name.charCodeAt(i);
    if (b >= 65 && b <= 90) out += String.fromCharCode(b + 32);
    else if ((b >= 97 && b <= 122) || (b >= 48 && b <= 57)) out += name[i];
  }
  return out;
};
assert.strictEqual(oldPlain('Google Chrome'), newPlain('Google Chrome'));
row('plain app name', () => oldPlain('Visual Studio Code'),
  () => newPlain('Visual Studio Code'), 100000);

// 7) chunk buckets
const lines = Array.from({ length: 120 }, (_, i) =>
  `[${i}] ${i % 3 ? 'Button' : 'StaticText'} Label ${i}`);
const rank = l => l.includes('StaticText') ? 2 : 0;
const oldChunk = () => {
  const buckets = [[], [], []];
  for (const l of lines) buckets[rank(l)].push(l);
  const kept = []; let used = 0;
  for (const l of buckets[0].concat(buckets[1], buckets[2])) {
    if (used + l.length > 2600 && kept.length) continue;
    kept.push(l); used += l.length + 1;
  }
  return kept;
};
const newChunk = () => {
  const buckets = [[], [], []];
  for (const l of lines) buckets[rank(l)].push(l);
  const kept = []; let used = 0;
  for (const bucket of buckets) for (const l of bucket) {
    if (used + l.length > 2600 && kept.length) continue;
    kept.push(l); used += l.length + 1;
  }
  return kept;
};
assert.deepStrictEqual(oldChunk(), newChunk());
row('observation chunk', oldChunk, newChunk, 20000);

// 8) CDP compress churn (discard case: big churn, diff not sent)
const oldLabels = Array.from({ length: 80 }, (_, i) => `Label ${i}`);
const newLabels = Array.from({ length: 80 }, (_, i) => `Other ${i}`);
const oldCompress = () => {
  const o = new Set(oldLabels), n = new Set(newLabels);
  const added = newLabels.filter(l => !o.has(l));
  const gone = oldLabels.filter(l => !n.has(l));
  if (added.length + gone.length > Math.max(4, newLabels.length / 2)) return null;
  return added.map(l => '+ ' + l).concat(gone.map(l => '- ' + l));
};
const newCompress = () => {
  const o = new Set(oldLabels), n = new Set(newLabels);
  let churn = 0;
  for (const l of newLabels) if (!o.has(l)) churn++;
  for (const l of oldLabels) if (!n.has(l)) churn++;
  if (churn > Math.max(4, newLabels.length / 2)) return null;
  const out = [];
  for (const l of newLabels) if (!o.has(l)) out.push('+ ' + l);
  for (const l of oldLabels) if (!n.has(l)) out.push('- ' + l);
  return out;
};
assert.strictEqual(oldCompress(), newCompress());
row('cdp compress discard', oldCompress, newCompress, 20000);
console.log('cont9 bench parity asserts pass');
