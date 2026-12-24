const { test } = require('node:test');
const assert = require('node:assert');
const { activeDisplay, lookDisplay, describeDisplays } = require('./displays');

const D = [
  { id: 1, bounds: { x: 0, y: 0, width: 1920, height: 1080 } },
  { id: 2, bounds: { x: 1920, y: 0, width: 2560, height: 1440 } },
  { id: 3, bounds: { x: -1280, y: 200, width: 1280, height: 800 } },
];

test('activeDisplay follows cursor until pinned', () => {
  assert.equal(activeDisplay(D, null, D[0]).id, 1);
  assert.equal(activeDisplay(D, 2, D[0]).id, 2);
  assert.equal(activeDisplay(D, '2', D[0]).id, 2); // ids stringify in Electron
});

test('unplugged pinned display falls back to cursor, never crashes', () => {
  assert.equal(activeDisplay(D, 99, D[2]).id, 3);
  assert.equal(activeDisplay([], null, null), null);
  assert.equal(activeDisplay(null, 1, D[0]).id, 1);
});

test('lookDisplay pins 1-based, 0 unpins, bad index errors honestly', () => {
  assert.equal(lookDisplay(D, 2).pinnedId, 2);
  assert.match(lookDisplay(D, 2).message, /display 2 \(2560x1440\)/);
  assert.equal(lookDisplay(D, 0).pinnedId, null);
  assert.match(lookDisplay(D, 4).error, /no display 4.*3 display/);
  assert.match(lookDisplay(D, -1).error, /no display -1/);
  assert.match(lookDisplay([], 1).error, /0 display/);
});

test('describeDisplays marks cursor and pinned', () => {
  const text = describeDisplays(D, 1, 2);
  assert.match(text, /display 1: 1920x1080 at 0,0 \(cursor here\)/);
  assert.match(text, /display 2: 2560x1440 at 1920,0 \(pinned\)/);
  assert.match(text, /display 3: 1280x800 at -1280,200/);
  assert.match(describeDisplays(D, 1, null), /follows the cursor/);
  assert.match(describeDisplays([], 1, null), /^error:/);
});
