const { test } = require('node:test');
const assert = require('node:assert');
const { resample } = require('./audio');

test('48k mic chunk becomes 16k, same shape', () => {
  const in48 = Float32Array.from({ length: 4800 }, (_, i) => Math.sin(i / 100));
  const out = resample(in48, 48000, 16000);
  assert.equal(out.length, 1600);
  assert.ok(Math.abs(out[0] - in48[0]) < 1e-6);
  assert.ok(Math.abs(out[1599] - in48[4799]) < 1e-6);
});
test('same rate is identity, junk rates never crash', () => {
  const s = new Float32Array([0.1, -0.2]);
  assert.equal(resample(s, 16000, 16000), s);
  assert.equal(resample(s, 0, 16000), s);
  assert.equal(resample(null, 48000, 16000).length, 0);
  assert.equal(resample(new Float32Array(0), 48000, 16000).length, 0);
});
test('44.1k dictate buffer lands near 16k length', () => {
  const out = resample(new Float32Array(44100).fill(0.5), 44100, 16000);
  assert.ok(Math.abs(out.length - 16000) <= 1);
  assert.ok(Math.abs(out[8000] - 0.5) < 1e-6);
});
