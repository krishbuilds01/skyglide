// Cont49 Mac batch bench. JS mirrors, labelled: ratios are the point.
// "Jeth youtube kholo", bare "enter dabao",
// "har itvaar subah 9" and "roz pratah" all missed:
// each cost a model round trip or worse.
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
const STRIP = ['jeth ', 'saas ', 'bhanja ', 'bhatiji '];
const COMMANDS = { 'scroll down': 'down',
  'enter dabao': 'enter', 'escape dabao': 'escape',
  'tab dabao': 'tab' };
const SITES = { youtube: 'https://www.youtube.com',
  tavily: 'https://tavily.com',
  smallpdf: 'https://smallpdf.com' };
function intent(segIn) {
  let s = segIn, again = true;
  while (again) { again = false;
    for (const p of STRIP) if (s.startsWith(p)) {
      s = s.slice(p.length); again = true; }
    for (const t of [' bhatiji', ' poti', ' saali'])
      if (s.endsWith(t)) { s = s.slice(0, -t.length); again = true; } }
  if (COMMANDS[s]) return COMMANDS[s];
  if (s.startsWith('open ')) {
    const t = s.slice(5);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  if (s.endsWith(' kholo')) {
    const t = s.slice(0, -6);
    return SITES[t] ? ['browser_open', SITES[t]] : null;
  }
  return null;
}
assert.deepStrictEqual(intent('jeth youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.deepStrictEqual(intent('bhanja youtube kholo'),
  ['browser_open', 'https://www.youtube.com']);
assert.strictEqual(intent('scroll down bhatiji'), 'down');
assert.strictEqual(intent('scroll down poti'), 'down');
assert.strictEqual(intent('enter dabao'), 'enter');
assert.strictEqual(intent('escape dabao'), 'escape');
assert.deepStrictEqual(intent('open tavily'),
  ['browser_open', 'https://tavily.com']);
const GREET = new Set(['hey', 'jeth', 'saas', 'bhanja']);
const LIKE = new Set(['skyglide', 'skyglyidde', 'skyglayde']);
function wake(text) {
  const w = text.split(' '), joined = [];
  for (let i = 0; i < w.length; i++) {
    if (['sky', 'skye', 'skai'].includes(w[i]) &&
        ['glide', 'glyidde', 'glayde'].includes(w[i + 1])) {
      joined.push('skyglide'); i++;
    } else joined.push(w[i]);
  }
  const i = joined.findIndex((x) => LIKE.has(x));
  if (i < 0) return null;
  if (i === 0 || GREET.has(joined[i - 1]))
    return joined.slice(i + 1);
  return null;
}
assert.deepStrictEqual(wake('jeth skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('saas skyglide open chrome'),
  ['open', 'chrome']);
assert.deepStrictEqual(wake('hey sky glyidde open chrome'),
  ['open', 'chrome']);
assert.strictEqual(wake('the sky glyidde is on'), null);
const DAY = { itvaar: 'sunday', peer: 'monday', juma: 'friday' };
const DOM = { terahva: '13th', ikteesva: '31st' };
function schedule(text) {
  const p = text.split(' ');
  const out = [];
  for (let i = 0; i < p.length; i++) {
    if (DOM[p[i]] && out[out.length - 1] === 'monthly' &&
        p[i + 1] === 'din') {
      out.push(DOM[p[i]]); i++;
    } else if (p[i] === 'mahine') out.push('monthly');
    else if (p[i] === 'pratah' || p[i] === 'subah')
      out.push('morning');
    else if (p[i] === 'madhyahna') out.push('afternoon');
    else if (p[i] === 'roz') out.push('daily');
    else if (p[i] === 'har' && DAY[p[i + 1]]) {
      out.push('weekly', DAY[p[i + 1]]); i++;
    } else if (p[i] === 'ke' &&
        out[out.length - 1] === 'monthly') {
      // ke is grammar there
    } else out.push(p[i]);
  }
  return out;
}
assert.deepStrictEqual(
  schedule('mahine ke terahva din subah 9'),
  ['monthly', '13th', 'morning', '9']);
assert.deepStrictEqual(schedule('har itvaar subah 9'),
  ['weekly', 'sunday', 'morning', '9']);
assert.deepStrictEqual(schedule('roz pratah 5'),
  ['daily', 'morning', '5']);
assert.deepStrictEqual(schedule('roz madhyahna 2'),
  ['daily', 'afternoon', '2']);
row('jeth-open', () => intent('open youtube'),
  () => intent('jeth youtube kholo'), 20000);
row('enter-dabao', () => intent('scroll down'),
  () => intent('enter dabao'), 20000);
row('itvaar', () => schedule('roz subah 9'),
  () => schedule('har itvaar subah 9'), 20000);
console.log('cont49 ok');
