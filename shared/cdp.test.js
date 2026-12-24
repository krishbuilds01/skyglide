const { test } = require('node:test');
const assert = require('node:assert');
const { createCdp } = require('./cdp');

class FakeWS {
  constructor(url) { this.url = url; this.readyState = 0; this.sent = []; FakeWS.all.push(this); }
  send(data) {
    this.sent.push(JSON.parse(data));
    const { id } = JSON.parse(data);
    queueMicrotask(() => this.onmessage({ data: JSON.stringify(
      { id, result: { result: { value: 'v' + id } } }) }));
  }
  open() { this.readyState = 1; this.onopen && this.onopen(); }
  close() { this.readyState = 3; this.onclose && this.onclose(); }
}
FakeWS.all = [];

test('concurrent calls while connecting share one socket, both resolve', async () => {
  FakeWS.all = [];
  const run = createCdp(FakeWS);
  const a = run('ws://x', '1'), b = run('ws://x', '2');
  assert.equal(FakeWS.all.length, 1);
  FakeWS.all[0].open();
  assert.deepEqual(await Promise.all([a, b]), ['v1', 'v2']);
  assert.equal(await run('ws://x', '3'), 'v3'); // reused, no new socket
  assert.equal(FakeWS.all.length, 1);
});

test('socket death fails pending fast; next call reconnects', async () => {
  FakeWS.all = [];
  const run = createCdp(FakeWS, 5000);
  const a = run('ws://x', '1');
  FakeWS.all[0].close();
  assert.equal(await a, 'error: browser error');
  const b = run('ws://x', '2');
  assert.equal(FakeWS.all.length, 2);
  FakeWS.all[1].open();
  assert.equal(await b, 'v2');
});

test('page exception is an honest error', async () => {
  class Boom extends FakeWS {
    send(data) {
      const { id } = JSON.parse(data);
      queueMicrotask(() => this.onmessage({ data: JSON.stringify(
        { id, result: { exceptionDetails: { text: 'x' } } }) }));
    }
  }
  FakeWS.all = [];
  const run = createCdp(Boom);
  const a = run('ws://x', 'boom()');
  FakeWS.all[0].open();
  assert.match(await a, /^error: page script failed/);
});

test('replaced socket fails its pending calls fast, not at the bail', async () => {
  class Silent extends FakeWS { send(data) { this.sent.push(JSON.parse(data)); } }
  FakeWS.all = [];
  const run = createCdp(Silent, 5000);
  const a = run('ws://old', '1');
  FakeWS.all[0].open(); // sent, never answered
  const b = run('ws://new', '2'); // new tab: replaces socket
  assert.equal(await a, 'error: browser error');
  FakeWS.all[1].open();
  assert.equal(FakeWS.all.length, 2);
  FakeWS.all[1].close();
  assert.equal(await b, 'error: browser error');
});

test('protocol error is an error, never fake done', async () => {
  class ProtoErr extends FakeWS {
    send(data) {
      const j = JSON.parse(data);
      this.onmessage({ data: JSON.stringify(
        { id: j.id, error: { code: -32000, message: 'no context' } }) });
    }
  }
  FakeWS.all = [];
  const run = createCdp(ProtoErr);
  const a = run('ws://x', '1');
  FakeWS.all[0].open();
  assert.match(await a, /^error: browser error/);
});
