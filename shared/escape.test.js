const { test } = require('node:test');
const assert = require('node:assert');
const { createEscape } = require('./escape');

// Same cases as Mac EscapeKeyTests.
test('first Esc stops, second hangs up, third starts over', () => {
  const esc = createEscape();
  assert.equal(esc.press(10, true, true), 'stop');
  assert.equal(esc.press(10.8, false, true), 'disconnect');
  assert.equal(esc.press(11, true, true), 'stop');
});

test('idle Esc only arms; stale arm expires', () => {
  const esc = createEscape();
  assert.equal(esc.press(10, false, true), 'ignore');
  assert.equal(esc.press(11, false, true), 'disconnect');
  const stale = createEscape();
  assert.equal(stale.press(10, true, true), 'stop');
  assert.equal(stale.press(12, true, true), 'stop');
});

test('disconnected Esc is not ours', () => {
  const esc = createEscape();
  assert.equal(esc.press(10, true, false), 'ignore');
  assert.equal(esc.press(10.5, true, false), 'ignore');
});
