const test = require('node:test');
const assert = require('node:assert');
const { parseIntents, isStop, isDupe, behaviorFor, schedulingFor } = require('./instant');

const keys = (t) => parseIntents(t).map((i) => i.key);

test('instant: open fires on first clear intent', () => {
  assert.deepStrictEqual(keys('open youtube'), ['nav:https://www.youtube.com']);
  assert.deepStrictEqual(keys('hey skyglide open chrome'), ['open_app:chrome']);
  assert.deepStrictEqual(keys('go to prime video'), ['nav:https://www.primevideo.com']);
  assert.deepStrictEqual(keys('open github.com'), ['nav:https://github.com']);
  assert.deepStrictEqual(keys('open whatsapp'), ['open_app:whatsapp']);
});

test('instant: queued steps while still talking', () => {
  assert.deepStrictEqual(keys('open youtube go mr beast'),
    ['nav:https://www.youtube.com', 'search:youtube:mr beast']);
  assert.deepStrictEqual(keys('open youtube and search mr beast'),
    ['nav:https://www.youtube.com', 'search:youtube:mr beast']);
  assert.deepStrictEqual(keys('open youtube play lofi beats'),
    ['nav:https://www.youtube.com', 'search:youtube:lofi beats']);
});

test('instant: partials and unclear speech wait for the model', () => {
  for (const t of ['open you', 'open', 'search mr', "don't open youtube",
    'what is youtube', 'find my resume', 'open my files please',
    'should i open youtube', 'play lofi', 'go mr beast', ''])
    assert.deepStrictEqual(keys(t), [], t);
  assert.deepStrictEqual(keys('search go pro camera'), ['search:google:go pro camera']);
  assert.deepStrictEqual(keys('search cats on youtube'), ['search:youtube:cats']);
});

test('instant: fake partial transcription stream fires once, in order', () => {
  // Simulated inputTranscription fragments accumulating mid-utterance.
  const partials = ['open', 'open you', 'open youtube', 'open youtube go',
    'open youtube go mr', 'open youtube go mr beast'];
  const fired = new Map();
  const order = [];
  for (const p of partials)
    for (const intent of parseIntents(p))
      if (!fired.has(intent.key)) { fired.set(intent.key, Date.now()); order.push(intent.key); }
  assert.deepStrictEqual(order,
    ['nav:https://www.youtube.com', 'search:youtube:mr beast']);
});

test('instant: model repeats are deduped, new work is not', () => {
  const now = Date.now();
  const fired = new Map([['nav:https://www.youtube.com', now],
    ['search:youtube:mr beast', now], ['open_app:chrome', now]]);
  assert.ok(isDupe({ name: 'browser_open', args: { url: 'https://www.youtube.com/' } }, fired, now));
  assert.ok(isDupe({ name: 'navigate', args: { url: 'https://www.youtube.com/feed' } }, fired, now));
  assert.ok(isDupe({ name: 'browser_open',
    args: { url: 'https://www.youtube.com/results?search_query=mr+beast' } }, fired, now));
  assert.ok(isDupe({ name: 'open_app', args: { name: 'Chrome' } }, fired, now));
  assert.ok(!isDupe({ name: 'browser_click', args: { label: 'MrBeast' } }, fired, now));
  assert.ok(!isDupe({ name: 'browser_open', args: { url: 'https://github.com' } }, fired, now));
  assert.ok(!isDupe({ name: 'open_app', args: { name: 'chrome' } }, fired, now + 21000));
});

test('instant: async contract, confirm stays blocking', () => {
  assert.strictEqual(behaviorFor('click'), 'NON_BLOCKING');
  assert.strictEqual(behaviorFor('browser_open'), 'NON_BLOCKING');
  assert.strictEqual(behaviorFor('confirm'), 'BLOCKING');
  assert.strictEqual(behaviorFor('end_call'), 'BLOCKING');
  assert.strictEqual(schedulingFor('click', false), 'SILENT');
  assert.strictEqual(schedulingFor('click', true), 'WHEN_IDLE');
  assert.strictEqual(schedulingFor('confirm', true), null);
  assert.ok(isStop('stop') && isStop('never mind') && !isStop('stop the music'));
});
