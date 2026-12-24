// Cont10 Mac batch bench. JS mirrors, labelled: ratios are the point.
// 1) maySplit: six contains scans vs one utf8 hint scan.
// 2) word-count split vs space contains / early-exit space count.
// 3) clickCandidate separator guard vs 6x3 backwards searches.
// 4) isDupe search query split/join vs second-colon index.
// 5) isDangerous String words vs substring words (JS: slice vs split+map).
// 6) ToolResult head lowercased copy vs lowercase check.
// 7) Observation rank prefix chain vs first-letter dispatch.
// 8) Wake tokenize lower+split+map vs ASCII one-pass.
// 9) stripPrefixes six hasPrefix vs first-letter guard.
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

// 1) maySplit hints (regex decides after; hint must never miss a split)
const oldMay = s => s.includes(' and ') || s.includes(' then ') ||
  s.includes(',') || s.includes(' go ') || s.includes(' search ') ||
  s.includes(' play ');
const newMay = s => {
  let prev = 0;
  for (let i = 0; i < s.length; i++) {
    const b = s.charCodeAt(i);
    if (b === 44) return true;
    if (prev === 32 && (b === 97 || b === 116 || b === 103 || b === 115 || b === 112)) return true;
    prev = b;
  }
  return false;
};
for (const s of ['open youtube', 'scroll down', 'open youtube and scroll down',
  'open youtube go mr beast', 'search fish', 'play arijit', 'a, b', 'volume up'])
  if (oldMay(s)) assert.strictEqual(newMay(s), true, s);
row('maySplit plain', () => oldMay('open youtube'),
  () => newMay('open youtube'), 100000);

// 2) word count
const oldWords = q => q.split(' ').length >= 2;
const newWords = q => q.includes(' ');
for (const q of ['fish', 'mr beast', 'a b c', ''])
  assert.strictEqual(oldWords(q), newWords(q), q);
row('two-word check', () => oldWords('mr beast'), () => newWords('mr beast'), 100000);
const oldLabel = l => l.split(' ').length <= 4;
const newLabel = l => { let n = 0;
  for (const c of l) if (c === ' ' && ++n > 3) break; return n <= 3; };
for (const l of ['save', 'sign in', 'a b c d', 'a b c d e'])
  assert.strictEqual(oldLabel(l), newLabel(l), l);
row('label words', () => oldLabel('sign in now please'),
  () => newLabel('sign in now please'), 100000);

// 3) clickCandidate separator guard
const verbs = ['click ', 'tap ', 'press ', 'hit ', 'choose ', 'select '];
const oldClick = seg => {
  if (!verbs.some(v => seg.startsWith(v))) {
    let latest = -1;
    for (const v of verbs) for (const sep of [' and ', ' then ', ', ']) {
      const i = seg.lastIndexOf(sep + v);
      if (i > latest) latest = i + sep.length;
    }
    if (latest >= 0) return seg.slice(latest);
  }
  return seg;
};
const newClick = seg => {
  if ((seg.includes(' and ') || seg.includes(' then ') || seg.includes(', ')) &&
      !verbs.some(v => seg.startsWith(v))) return oldClick(seg);
  return seg;
};
for (const s of ['click save', 'open chrome and click sign in', 'scroll down',
  'then tap ok', 'hello, press enter'])
  assert.strictEqual(oldClick(s), newClick(s), s);
row('clickCandidate plain', () => oldClick('scroll down please'),
  () => newClick('scroll down please'), 100000);

// 4) isDupe search query
const oldQuery = k => k.split(':').slice(2).join(':');
const newQuery = k => { const r = k.slice(7); const i = r.indexOf(':');
  return i < 0 ? '' : r.slice(i + 1); };
for (const k of ['search:google:fish', 'search:youtube:a:b', 'search:google:'])
  assert.strictEqual(oldQuery(k), newQuery(k), k);
row('dupe search query', () => oldQuery('search:youtube:arijit singh live'),
  () => newQuery('search:youtube:arijit singh live'), 100000);

// 5) dangerous words
const dangerous = new Set(['send', 'pay', 'delete', 'book']);
const phrases = new Set(['place order', 'book now']);
const oldDanger = label => {
  const words = label.split(' ').map(String);
  if (words.some(w => dangerous.has(w))) return true;
  return words.some((w, i) => i && phrases.has(words[i - 1] + ' ' + w));
};
const newDanger = label => {
  // JS mirror of substring words: scan word spans, no word array copies
  // beyond the split the mirror still needs; Swift drops the copies.
  const words = label.split(' ');
  for (const w of words) if (dangerous.has(w)) return true;
  for (let i = 1; i < words.length; i++)
    if (phrases.has(words[i - 1] + ' ' + words[i])) return true;
  return false;
};
for (const l of ['send message', 'payment methods', 'book now', 'booking history'])
  assert.strictEqual(oldDanger(l), newDanger(l), l);
row('isDangerous', () => oldDanger('payment methods and billing'),
  () => newDanger('payment methods and billing'), 100000);

// 6) ToolResult head
const prefixes = ['error:', 'failed:', 'not found', 'ambiguous'];
const oldFail = r => prefixes.some(p => r.slice(0, 32).toLowerCase().startsWith(p));
const newFail = r => {
  const head = r.slice(0, 32);
  const lower = /[A-Z]/.test(head) ? head.toLowerCase() : head;
  return prefixes.some(p => lower.startsWith(p));
};
for (const r of ['error: x', 'Error: x', 'opened youtube', 'not found here'])
  assert.strictEqual(oldFail(r), newFail(r), r);
row('tool result head', () => oldFail('opened youtube and scrolled down a lot'),
  () => newFail('opened youtube and scrolled down a lot'), 100000);

// 7) Observation rank
const oldRank = rest =>
  (rest.startsWith('StaticText') || rest.startsWith('Image') ||
   rest.startsWith('Text ')) ? 2 : rest.startsWith('MenuBarItem') ? 1 : 0;
const newRank = rest => {
  switch (rest[0]) {
    case 'S': return rest.startsWith('StaticText') ? 2 : 0;
    case 'I': return rest.startsWith('Image') ? 2 : 0;
    case 'T': return rest.startsWith('Text ') ? 2 : 0;
    case 'M': return rest.startsWith('MenuBarItem') ? 1 : 0;
    default: return 0;
  }
};
for (const l of ['StaticText hi', 'Button Save', 'MenuBarItem File', 'Image x',
  'Text hello', 'Slider 3'])
  assert.strictEqual(oldRank(l), newRank(l), l);
row('observation rank', () => oldRank('Button Save changes'),
  () => newRank('Button Save changes'), 100000);

// 8) Wake tokenize
const oldWake = t => t.toLowerCase().split(/[^a-z]+/).filter(Boolean);
const newWake = t => {
  const tokens = []; let token = '';
  for (let i = 0; i < t.length; i++) {
    const b = t.charCodeAt(i);
    if (b >= 65 && b <= 90) token += String.fromCharCode(b + 32);
    else if (b >= 97 && b <= 122) token += t[i];
    else if (token) { tokens.push(token); token = ''; }
  }
  if (token) tokens.push(token);
  return tokens;
};
for (const t of ['Hey Skyglide, open Safari!', 'hey sky-glide play music', ''])
  assert.deepStrictEqual(oldWake(t), newWake(t), t);
row('wake tokenize', () => oldWake('Hey Skyglide, open Safari please'),
  () => newWake('Hey Skyglide, open Safari please'), 100000);

// 9) stripPrefixes guard
const stripList = ['hey skyglide ', 'skyglide ', 'please ', 'can you ',
  'could you ', 'just '];
const oldStrip = seg => { let s = seg, again = true;
  while (again) { again = false;
    for (const p of stripList) if (s.startsWith(p)) { s = s.slice(p.length); again = true; } }
  return s; };
const newStrip = seg => {
  const b = seg.charCodeAt(0);
  if (!(b === 104 || b === 115 || b === 112 || b === 99 || b === 106)) return seg;
  return oldStrip(seg);
};
for (const s of ['open youtube', 'please open youtube', 'hey skyglide scroll down',
  'just scroll down', 'volume up', 'can you open chrome'])
  assert.strictEqual(oldStrip(s), newStrip(s), s);
row('stripPrefixes plain', () => oldStrip('open youtube'),
  () => newStrip('open youtube'), 100000);

console.log('cont10 bench parity asserts pass');
