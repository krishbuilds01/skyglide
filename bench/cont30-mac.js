// Cont30 Mac batch bench. JS mirrors, labelled: ratios are the point.
// Local-model arg shapes were dropped/errored (numeric OTP text,
// aliases, fraction/percent coords, dy scroll, tool_calls shapes,
// "hey there skyglide"): each miss cost a whole model round trip.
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

// parseNumber mirror: fullwidth/Arabic digits, unicode minus, px,
// decimal comma vs grouping, book-length guard.
function parseNumber(value) {
  if (typeof value === 'number') return Number.isFinite(value) ? value : null;
  if (typeof value !== 'string' || Buffer.byteLength(value) > 64) return null;
  let cleaned = '';
  for (const ch of value) {
    const c = ch.codePointAt(0);
    if (c >= 0xFF10 && c <= 0xFF19) cleaned += String(c - 0xFF10);
    else if (c >= 0x660 && c <= 0x669) cleaned += String(c - 0x660);
    else if (c === 0x2212) cleaned += '-';
    else if (',_ \u00A0\u2009\u202F'.includes(ch)) cleaned += '\u0001';
    else cleaned += ch;
  }
  cleaned = cleaned.trim();
  for (const suf of ['px', 'pt'])
    if (cleaned.endsWith(suf)) cleaned = cleaned.slice(0, -2).trim();
  const marks = cleaned.split('\u0001').length - 1;
  if (marks === 1 && !cleaned.includes('.')) {
    const tail = cleaned.split('\u0001')[1];
    cleaned = tail.length >= 1 && tail.length <= 2
      ? cleaned.replace('\u0001', '.') : cleaned.replace('\u0001', '');
  } else cleaned = cleaned.replaceAll('\u0001', '');
  const n = Number(cleaned);
  return cleaned !== '' && Number.isFinite(n) ? n : null;
}
const oldParse = v => typeof v === 'string'
  ? Number(v.trim().replaceAll(',', '').replaceAll('_', '')) : v;
for (const [raw, want] of [['５００', 500], ['٥٠٠', 500], ['−500', -500],
  ['500px', 500], ['0,5', 0.5], ['1,000', 1000], ['1 000', 1000],
  ['1,00,000', 100000], [' 1,000 ', 1000]]) {
  assert.strictEqual(parseNumber(raw), want, raw);
}
assert.ok(Number.isNaN(oldParse('５００')));
assert.strictEqual(parseNumber('x'.repeat(100000)), null);

// flagValue mirror.
const flag = v => typeof v === 'string' && v.length <= 16 &&
  ['true', 'yes', 'yep', 'yeah', 'ok', 'okay', '1', '1.0', 'on', 'y',
   't', 'enabled'].includes(v.trim().toLowerCase().replace(/[.!]+$/, ''));
for (const v of ['yep', 'ok', '1.0', 'true.', 'enabled']) assert.ok(flag(v));
for (const v of ['off', 'no', '2', 'false']) assert.ok(!flag(v));

// normalizedArgs mirror (the shapes that errored before).
const ALIAS = { content: 'text', value: 'text', app: 'name',
  address: 'url', link: 'url', source: 'from', destination: 'to',
  when: 'spec', dir: 'direction', pressenter: 'press_enter',
  clear: 'clear_first', coordx: 'x', coordy: 'y' };
const CANON = ['x', 'y', 'text', 'name', 'url', 'from', 'to', 'key',
  'keys', 'message', 'direction', 'amount', 'press_enter',
  'clear_first', 'app', 'dy', 'dx', 'spec'];
const strip = k => k.toLowerCase().replace(/[^a-z0-9]/g, '');
function normalized(name, args) {
  const out = { ...args };
  const byStrip = {};
  for (const k of CANON) byStrip[strip(k)] = k;
  for (const [k, v] of Object.entries(args))
    for (const want of [byStrip[strip(k)], ALIAS[strip(k)]])
      if (want && out[want] === undefined) out[want] = v;
  if (out.key === undefined) out.key = out.keys;
  if (out.keys === undefined) out.keys = out.key;
  for (const k of ['position', 'point', 'coords'])
    if (Array.isArray(args[k])) {
      if (out.x === undefined) out.x = args[k][0];
      if (out.y === undefined) out.y = args[k][1];
    }
  for (const k of ['text', 'name', 'url', 'label', 'message'])
    if (typeof out[k] === 'number') out[k] = String(out[k]);
    else if (Array.isArray(out[k])) out[k] = out[k].join('\n');
  for (const k of ['x', 'y', 'width', 'height']) {
    const raw = out[k];
    if (typeof raw === 'string' && raw.trim().endsWith('%'))
      out[k] = parseNumber(raw.trim().slice(0, -1)) * 999 / 100;
    else { const v = parseNumber(raw); if (v > 0 && v < 1) out[k] = v * 999; }
  }
  if (name === 'scroll' && out.direction === undefined) {
    const dy = parseNumber(out.dy);
    if (dy) { out.direction = dy > 0 ? 'down' : 'up';
      if (out.amount === undefined) out.amount = Math.abs(dy); }
  }
  return out;
}
assert.strictEqual(normalized('type', { text: 123456 }).text, '123456');
assert.strictEqual(normalized('type', { content: 'hi\n' }).text, 'hi\n');
assert.strictEqual(normalized('press_key', { keys: 'enter' }).key, 'enter');
assert.strictEqual(normalized('open_app', { app: 'Chrome' }).name, 'Chrome');
assert.strictEqual(normalized('tile_windows', { app: 'Chrome' }).app, 'Chrome');
assert.strictEqual(normalized('navigate', { address: 'x.com' }).url, 'x.com');
assert.strictEqual(normalized('click', { X: 500 }).x, 500);
assert.deepStrictEqual(
  (({ x, y }) => [x, y])(normalized('click', { position: [500, 250] })),
  [500, 250]);
assert.strictEqual(normalized('click', { x: '50%' }).x, 499.5);
assert.strictEqual(normalized('click', { x: 0.5 }).x, 499.5);
assert.strictEqual(normalized('click', { x: 500 }).x, 500);
assert.strictEqual(normalized('click', { x: 0 }).x, 0);
assert.strictEqual(normalized('click', { x: 1 }).x, 1);
const sc = normalized('scroll', { dy: -500 });
assert.strictEqual(sc.direction, 'up'); assert.strictEqual(sc.amount, 500);
// Exact canonical wins over alias.
assert.strictEqual(
  normalized('type', { text: 'real', content: 'alias' }).text, 'real');

// LocalBrain shapes mirror: tool_calls, name->args map, inline args,
// OpenAI function dict, bare tool.
function toolsOf(object) {
  const listed = object.tools ?? object.tool_calls ?? object.actions;
  let raw;
  if (Array.isArray(listed)) raw = listed;
  else if (listed && typeof listed === 'object')
    raw = (listed.name || listed.action)
      ? [listed]
      : Object.keys(listed).sort()
          .map(k => ({ name: k, args: listed[k] || {} }));
  else raw = (object.name || object.action) ? [object] : [];
  return raw.map(tool => {
    const nested = typeof tool.function === 'object' ? tool.function : null;
    const name = tool.name || tool.tool || tool.action ||
      (typeof tool.function === 'string' ? tool.function : nested?.name) || '';
    let args = tool.args || tool.arguments || tool.parameters ||
      tool.input || nested?.arguments || {};
    if (typeof args === 'string') args = JSON.parse(args);
    for (const [k, v] of Object.entries(tool))
      if (!['name', 'tool', 'action', 'function', 'args', 'arguments',
            'parameters', 'input', 'id', 'type'].includes(k) &&
          args[k] === undefined) args[k] = v;
    return { name, args };
  }).filter(t => t.name);
}
assert.strictEqual(toolsOf({ tool_calls: [{ name: 'click', x: 500 }] })[0].args.x, 500);
assert.strictEqual(toolsOf({ tools: { click: { x: 1 } } })[0].name, 'click');
assert.strictEqual(toolsOf({ action: 'wait' })[0].name, 'wait');
assert.strictEqual(toolsOf({ name: 'click', args: { x: 2 } })[0].args.x, 2);
assert.strictEqual(toolsOf({ tool_calls: [{ type: 'function',
  function: { name: 'click', arguments: '{"x":3}' } }] })[0].args.x, 3);

// Wake filler mirror.
const GREET = new Set(['hey', 'hi', 'hello', 'ok', 'okay', 'please']);
const FILLER = new Set(['there', 'so', 'then', 'now']);
function wake(words) {
  const i = words.indexOf('skyglide');
  if (i < 0) return false;
  return i === 0 || GREET.has(words[i - 1]) ||
    (i > 1 && FILLER.has(words[i - 1]) && GREET.has(words[i - 2]));
}
assert.ok(wake(['hey', 'there', 'skyglide']));
assert.ok(wake(['ok', 'so', 'skyglide']));
assert.ok(!wake(['the', 'skyglide', 'app']));
assert.ok(!wake(['hey', 'there', 'friend', 'skyglide']));

// Speed: normal-path cost of normalization vs reading args raw.
// The win is the avoided error+retry round trip (seconds); this
// row only proves the door tax stays sub-microsecond-ish.
const normal = { x: 500, y: 250 };
row('normalizedArgs normal click', () => normal.x,
  () => normalized('click', normal).x, 50000);
const book = '9'.repeat(100000);
row('parseNumber book string', () => oldParse(book),
  () => parseNumber(book), 2000);
row('parseNumber normal', () => oldParse('500'),
  () => parseNumber('500'), 100000);
console.log('cont30 bench ok');
