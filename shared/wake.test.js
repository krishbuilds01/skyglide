const { test } = require('node:test');
const assert = require('node:assert');
const { isWakeLine, isWakePhrase } = require('./wake');

test('only an exact WAKE line wakes', () => {
  assert.equal(isWakeLine('WAKE'), true);
  assert.equal(isWakeLine(' wake \n'), true);
  assert.equal(isWakeLine('WAKE up'), false);
  assert.equal(isWakeLine('{"text":"hey skyglide"}'), false);
  assert.equal(isWakeLine(''), false);
  assert.equal(isWakeLine(null), false);
});

test('wake phrase tolerates small-model hearings', () => {
  assert.equal(isWakePhrase('hey skyglide'), true);
  assert.equal(isWakePhrase('Hey, Sky Glide!'), true);
  assert.equal(isWakePhrase('hey skyglide open chrome'), true);
  assert.equal(isWakePhrase('skyglide'), false);
  assert.equal(isWakePhrase('hey sky'), false);
  assert.equal(isWakePhrase('they skyglide'), false);
});

test('small-model mishearings of the wake phrase', () => {
  assert.equal(isWakePhrase('hey sky glyde'), true);
  assert.equal(isWakePhrase('hey skiglide'), true);
  assert.equal(isWakePhrase('hey skyglides'), false);
});
