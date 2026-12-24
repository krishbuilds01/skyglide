const { test } = require('node:test');
const assert = require('node:assert');
const http = require('http');
const { createSpeech, encodeWav } = require('./speech');

test('encodeWav writes a valid 16 kHz mono wav header and clips', () => {
  const wav = encodeWav(new Float32Array([0, 0.5, -0.5, 2, -2]));
  const v = new DataView(wav.buffer);
  assert.equal(String.fromCharCode(...wav.slice(0, 4)), 'RIFF');
  assert.equal(v.getUint32(24, true), 16000);
  assert.equal(v.getUint16(22, true), 1);
  assert.equal(wav.length, 44 + 10);
  assert.equal(v.getInt16(44, true), 0);
  assert.equal(v.getInt16(44 + 6, true), 32767);
  assert.equal(v.getInt16(44 + 8, true), -32767);
});

// Real local server speaking the documented contract.
function serve(handler) {
  const server = http.createServer((req, res) => {
    let body = '';
    req.on('data', (c) => { body += c; });
    req.on('end', () => handler(req.url, JSON.parse(body || '{}'), res));
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () =>
    resolve({ server, base: 'http://127.0.0.1:' + server.address().port })));
}
const json = (res, obj) => {
  res.writeHead(200, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(obj));
};

test('transcribe and speak round-trip the contract', async () => {
  const { server, base } = await serve((url, body, res) => {
    if (url === '/transcribe') return json(res, { text: ' open chrome ' });
    if (url === '/speak') return json(res, { audio: 'UklGRg==' });
    res.writeHead(404); res.end();
  });
  const speech = createSpeech({ base });
  assert.equal(await speech.transcribe('UklGRg=='), 'open chrome');
  assert.equal(await speech.speak('Done.'), 'UklGRg==');
  server.close();
});

test('no server = null, and backoff stops hammering a dead port', async () => {
  const { server, base } = await serve((url, body, res) => json(res, {}));
  await new Promise((r) => server.close(r));
  let calls = 0;
  const speech = createSpeech({ base, fetch: (...a) => { calls++; return fetch(...a); } });
  assert.equal(await speech.transcribe('UklGRg=='), null);
  assert.equal(await speech.transcribe('UklGRg=='), null);
  assert.equal(calls, 1); // repeat served by the 60 s backoff
  // Backoff is per path: a dead /transcribe must not block /speak.
  assert.equal(await speech.speak('Done.'), null);
  assert.equal(await speech.speak('Done.'), null);
  assert.equal(calls, 2);
});

test('empty input never hits the network; bad shapes are null', async () => {
  const { server, base } = await serve((url, body, res) => json(res, { nope: 1 }));
  const speech = createSpeech({ base });
  assert.equal(await speech.transcribe(''), null);
  assert.equal(await speech.speak('  '), null);
  assert.equal(await speech.transcribe('UklGRg=='), null);
  server.close();
});
