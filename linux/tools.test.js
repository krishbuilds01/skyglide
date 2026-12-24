const { test } = require('node:test');
const assert = require('node:assert');
const { keyCombo, toPx, clickArgs, scrollArgs, regions, parseLocalReply } = require('./tools');

test('keyCombo maps names to xdotool syntax', () => {
  assert.equal(keyCombo('ctrl+shift+t'), 'ctrl+shift+t');
  assert.equal(keyCombo('cmd+l'), 'super+l');
  assert.equal(keyCombo('enter'), 'Return');
  assert.equal(keyCombo('f5'), 'F5');
  assert.equal(keyCombo('banana'), null);
  assert.equal(keyCombo(''), null);
});

test('toPx maps 0-999 onto a display with offset', () => {
  assert.equal(toPx(0, 0, 1920), 0);
  assert.equal(toPx(999, 0, 1920), 1919);
  assert.equal(toPx(500, 1920, 1920), 2880);
  assert.equal(toPx(5000, 0, 100), 99);
});

test('clickArgs and scrollArgs build xdotool argv', () => {
  assert.deepEqual(clickArgs(10, 20, 1, 2),
    ['mousemove', '10', '20', 'click', '1', 'click', '1']);
  assert.deepEqual(scrollArgs(5, 6, 'down', 500),
    ['mousemove', '5', '6', 'click', '--repeat', '13', '--delay', '10', '5']);
  assert.equal(scrollArgs(0, 0, 'up', 40)[8], '4');
});

test('regions tiles quadrants and halves', () => {
  const wa = { x: 0, y: 0, width: 1920, height: 1080 };
  assert.deepEqual(regions('quadrants', wa)[3], [960, 540, 960, 540]);
  assert.deepEqual(regions('halves', wa)[1], [960, 0, 960, 1080]);
  assert.equal(regions('nope', wa), null);
});

test('parseLocalReply extracts tool JSON from prose', () => {
  const r = parseLocalReply('Sure! ```json\n{"say":"Opening","tools":[{"name":"navigate","args":{"url":"youtube.com"}}],"done":false}\n```');
  assert.equal(r.say, 'Opening');
  assert.equal(r.tools[0].name, 'navigate');
  assert.equal(r.done, false);
  assert.equal(parseLocalReply('no json here'), null);
  assert.deepEqual(parseLocalReply('{"done":true}').tools, []);
});
