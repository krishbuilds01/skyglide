// Cont7 Mac batch bench. JS mirrors, labelled: ratios/counts are the point.
// 1) Endpoint.score: split/map all words vs last word + space count.
// 2) Tiers.isDangerous: 14x3 affix scans vs word/bigram sets.
// 3) Observation.chunk: sort 88 lines vs 3-bucket partition.
// 4) CDPDiff labels/url: components/trim/filter vs substring walk.
// 5) cacheKey already-a-key fast path vs full pipeline.
// 6) LiveFailure.classify: 5 regexes vs literal contains.
// 7) Instant.isDupe host/query: URL parse per key vs string scan once.
// 8) wantsBrowser: 7 substring scans vs whole-word set ("display" bug).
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

// 1) endpoint
const dangling = new Set(['and','then','aur','phir','toh']);
const complete = new Set(['now','please','karo','kholo','do']);
const clean = s => s.toLowerCase().trim().replace(/\s+/g, ' ');
const oldScore = t => { const w = clean(t).split(' ');
  if (dangling.has(w[w.length-1])) return 0.1;
  if (complete.has(w[w.length-1])) return 0.85;
  return w.length <= 2 ? 0.55 : 0.7; };
const newScore = t => { const c = clean(t);
  const last = c.slice(c.lastIndexOf(' ') + 1);
  if (dangling.has(last)) return 0.1;
  if (complete.has(last)) return 0.85;
  return (c.match(/ /g) || []).length <= 1 ? 0.55 : 0.7; };
for (const t of ['open chrome and','youtube khol do','scroll down','open youtube and scroll down now'])
  assert.strictEqual(oldScore(t), newScore(t), t);
row('endpoint score', () => oldScore('open youtube and scroll down a little please'),
  () => newScore('open youtube and scroll down a little please'), 50000);

// 2) dangerous
const labels = ['send','pay','buy','checkout','place order','submit','post',
  'delete','transfer','purchase','confirm payment','empty trash','erase',
  'factory reset','unsubscribe'];
const forms = labels.map(l => [l + ' ', ' ' + l, ' ' + l + ' ']);
const words = new Set(labels.filter(l => !l.includes(' ')));
const phrases = new Set(labels.filter(l => l.includes(' ')));
const oldDanger = raw => { const l = clean(raw);
  return labels.includes(l) || forms.some(f =>
    l.startsWith(f[0]) || l.endsWith(f[1]) || l.includes(f[2])); };
const newDanger = raw => { const l = clean(raw);
  if (labels.includes(l)) return true;
  const w = l.split(' ');
  if (w.some(x => words.has(x))) return true;
  return w.some((x, i) => i && phrases.has(w[i-1] + ' ' + x)); };
for (const t of ['Send','Send message','Deleted items','Payment methods',
  'Place order','please empty trash now','Settings','Unsubscribe'])
  assert.strictEqual(oldDanger(t), newDanger(t), t);
row('isDangerous safe label', () => oldDanger('Notification settings'),
  () => newDanger('Notification settings'), 50000);

// 3) chunk partition
const lines = Array.from({length: 88}, (_, i) =>
  i % 3 === 0 ? `[${i}] Button item ${i}` :
  i % 3 === 1 ? `[${i}] MenuBarItem menu ${i}` : `[${i}] StaticText text ${i}`);
const rank = l => l.includes('StaticText') ? 2 : l.includes('MenuBarItem') ? 1 : 0;
const oldChunk = () => lines.map((l, i) => [rank(l), i, l])
  .sort((a, b) => a[0] - b[0] || a[1] - b[1]).map(x => x[2]);
const newChunk = () => { const b = [[], [], []];
  for (const l of lines) b[rank(l)].push(l);
  return [...b[0], ...b[1], ...b[2]]; };
assert.deepStrictEqual(oldChunk(), newChunk());
row('observation order 88 lines', oldChunk, newChunk, 20000);

// 4) CDP labels/url
const read = 'Title | https://youtube.com\n' + 'body text '.repeat(80) +
  '\nClickable: Home | Shorts | Subscriptions | Library | History | Settings';
const oldLabels = () => read.slice(read.indexOf('Clickable: ') + 11)
  .split(' | ').map(x => x.trim()).filter(Boolean);
const newLabels = () => { const out = []; let rest = read.slice(read.indexOf('Clickable: ') + 11);
  while (true) { const cut = rest.indexOf(' | ');
    const piece = (cut < 0 ? rest : rest.slice(0, cut)).trim();
    if (piece) out.push(piece);
    if (cut < 0) break; rest = rest.slice(cut + 3); }
  return out; };
assert.deepStrictEqual(oldLabels(), newLabels());
const oldUrl = () => read.split('\n')[0].split(' | ').pop();
const newUrl = () => { const line = read.slice(0, read.indexOf('\n'));
  return line.slice(line.lastIndexOf(' | ') + 3); };
assert.strictEqual(oldUrl(), newUrl());
row('cdp labels+url', () => [oldLabels(), oldUrl()],
  () => [newLabels(), newUrl()], 20000);

// 5) cacheKey fast path (mirror of the clean check + full pipeline shape)
const synonyms = { star: 'favorite', mic: 'microphone', trash: 'delete' };
const fold = s => s.split(' ').map(t =>
  t.length > 3 && t.endsWith('s') && !t.endsWith('ss') ? t.slice(0, -1) : t).join(' ');
const oldKey = raw => { const k = raw.trim();
  if (synonyms[k.toLowerCase()]) return fold(synonyms[k.toLowerCase()]);
  return fold(k.toLowerCase().split(/\s+/).join(' ').replace(/[…\.]+$/, '')); };
const isKey = s => !synonyms[s] && /^[a-z0-9-]+( [a-z0-9-]+)*$/.test(s) &&
  !s.split(' ').some(w => w.length > 3 && w.endsWith('s'));
const newKey = raw => isKey(raw) ? raw : oldKey(raw);
for (const t of ['save','sign in','Settings','Downloads','star','Save…','news'])
  assert.strictEqual(oldKey(t), newKey(t), t);
row('cacheKey already-key', () => oldKey('sign in'), () => newKey('sign in'), 50000);

// 6) classify
const oldClassify = raw => { const t = raw.toLowerCase();
  const has = p => new RegExp(p).test(t);
  if (has('api[ _]key not valid|invalid api key|unauthenticated')) return 'invalidKey';
  if (has('response modalit')) return 'modalityRefused';
  if (has('rate limit|too many requests|per minute|requests per')) return 'rateLimited';
  if (has('quota|resource[ _]exhausted|billing|credits|prepayment|free[ _-]?tier|429')) return 'billing';
  if (has('unavailable|internal error|try again later|deadline|503|500')) return 'unavailable';
  return 'unknown'; };
const newClassify = raw => { const t = raw.toLowerCase();
  const has = ps => ps.some(p => t.includes(p));
  if (has(['api key not valid','api_key not valid','invalid api key','unauthenticated'])) return 'invalidKey';
  if (has(['response modalit'])) return 'modalityRefused';
  if (has(['rate limit','too many requests','per minute','requests per'])) return 'rateLimited';
  if (has(['quota','resource exhausted','resource_exhausted','billing','credits','prepayment','free tier','free-tier','free_tier','freetier','429'])) return 'billing';
  if (has(['unavailable','internal error','try again later','deadline','503','500'])) return 'unavailable';
  return 'unknown'; };
for (const t of ['API key not valid','quota exceeded','free-tier limit','503 unavailable','weird close'])
  assert.strictEqual(oldClassify(t), newClassify(t), t);
row('classify close reason', () => oldClassify('session closed unexpectedly'),
  () => newClassify('session closed unexpectedly'), 20000);

// 7) isDupe host/query: 8 fired keys, model reopens youtube /feed
const fired = ['nav:https://www.youtube.com','search:youtube:mr beast',
  'cmd:scroll:down:','nav:https://github.com','search:google:swift',
  'open_app:chrome','nav:https://www.google.com','cmd:hotkey:cmd+w:'];
const callUrl = 'https://www.youtube.com/feed';
const oldDupe = () => fired.some(k => {
  if (k.startsWith('search:')) {
    const got = new URL(callUrl).searchParams.get('search_query');
    return got === k.split(':').slice(2).join(':');
  }
  if (k.startsWith('nav:')) {
    const p = new URL(callUrl);
    return p.host === new URL(k.slice(4)).host &&
      ['', '/', '/feed', '/home'].includes(p.pathname);
  }
  return false; });
const hostOf = u => { const r = u.slice(u.indexOf('://') + 3);
  return r.slice(0, Math.min(...['/','?','#'].map(c => {
    const i = r.indexOf(c); return i < 0 ? r.length : i; }))).toLowerCase(); };
const newDupe = () => { const h = hostOf(callUrl);
  const path = callUrl.slice(callUrl.indexOf('/', callUrl.indexOf('://') + 3));
  return fired.some(k => k.startsWith('nav:') && h === hostOf(k.slice(4)) &&
    ['', '/', '/feed', '/home'].includes(path)); };
assert.strictEqual(oldDupe(), newDupe());
row('isDupe 8 fired keys', oldDupe, newDupe, 20000);

// 8) wantsBrowser: substring warmed on "display"; whole-word does not.
const warmWords = ['chrome','browser','youtube','google','search','website','play'];
const oldWarm = s => warmWords.some(w => s.includes(w));
const warmSet = new Set([...warmWords, 'gaana', 'video']);
const newWarm = s => { let start = -1;
  for (let i = 0; i <= s.length; i++) {
    const c = s[i];
    const code = s.charCodeAt(i);
    if ((code >= 97 && code <= 122) || (code >= 48 && code <= 57)) { if (start < 0) start = i; }
    else if (start >= 0) { if (warmSet.has(s.slice(start, i))) return true; start = -1; }
  }
  return false; };
assert.strictEqual(oldWarm('display settings'), true); // the bug
assert.strictEqual(newWarm('display settings'), false);
assert.strictEqual(newWarm('open youtube'), true);
assert.strictEqual(newWarm('play arijit'), true);
row('wantsBrowser partial', () => oldWarm('open display settings and scroll down'),
  () => newWarm('open display settings and scroll down'), 50000);

console.log('parity: endpoint/dangerous/chunk/cdp/cacheKey/classify/dupe OK; warm display-bug fixed');
