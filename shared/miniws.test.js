// Real-socket tests for the CDP WebSocket client: a tiny in-process WS
// server speaks just enough RFC 6455 to prove handshake, masked send,
// fragmented + large receives, ping/pong, close and refused connections.
const { test } = require('node:test');
const assert = require('node:assert');
const net = require('net'); const crypto = require('crypto');
const { MiniWS } = require('./miniws');

function frame(firstByte, payload) { // server frames are unmasked
  const len = payload.length;
  const head = len < 126 ? Buffer.from([firstByte, len])
    : len < 65536 ? Buffer.from([firstByte, 126, len >> 8, len & 255])
    : (() => { const h = Buffer.alloc(10); h[0] = firstByte; h[1] = 127;
        h.writeBigUInt64BE(BigInt(len), 2); return h; })();
  return Buffer.concat([head, payload]);
}

// Echo server: replies to each text message, optionally fragmented, and
// pings first when asked. Records pong/close so tests can assert them.
function serve(opts = {}) {
  const seen = { messages: [], pongs: 0, closed: false };
  const socks = new Set();
  const server = net.createServer((sock) => {
    socks.add(sock); sock.on('close', () => socks.delete(sock));
    let buf = Buffer.alloc(0), up = false;
    sock.on('data', (chunk) => {
      buf = Buffer.concat([buf, chunk]);
      if (!up) {
        const end = buf.indexOf('\r\n\r\n');
        if (end < 0) return;
        const key = /Sec-WebSocket-Key: (.+)\r/.exec(buf.subarray(0, end).toString())[1];
        const accept = crypto.createHash('sha1')
          .update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
        sock.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n' +
          'Connection: Upgrade\r\nSec-WebSocket-Accept: ' + accept + '\r\n\r\n');
        buf = buf.subarray(end + 4); up = true;
        if (opts.ping) sock.write(frame(0x89, Buffer.from('hi')));
      }
      for (;;) {
        if (buf.length < 2) return;
        const op = buf[0] & 0x0f;
        let len = buf[1] & 0x7f, off = 2;
        if (len === 126) { if (buf.length < 4) return; len = buf.readUInt16BE(2); off = 4; }
        else if (len === 127) { if (buf.length < 10) return; len = Number(buf.readBigUInt64BE(2)); off = 10; }
        const masked = buf[1] & 0x80;
        if (masked) off += 4;
        if (buf.length < off + len) return;
        let payload = buf.subarray(off, off + len);
        if (masked) {
          const mask = buf.subarray(off - 4, off);
          payload = Buffer.from(payload.map((b, i) => b ^ mask[i % 4]));
        }
        buf = buf.subarray(off + len);
        if (op === 0x0a) seen.pongs++;
        else if (op === 8) { seen.closed = true; sock.end(); }
        else if (op === 1) {
          const text = payload.toString('utf8');
          seen.messages.push(text);
          const reply = Buffer.from('echo:' + text);
          if (opts.fragment) { // two frames: text(fin=0) + continuation(fin=1)
            const half = Math.floor(reply.length / 2);
            sock.write(frame(0x01, reply.subarray(0, half)));
            sock.write(frame(0x80, reply.subarray(half)));
          } else sock.write(frame(0x81, reply));
        }
      }
    });
    sock.on('error', () => {});
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () =>
    resolve({ seen, url: 'ws://127.0.0.1:' + server.address().port + '/devtools/page/1',
      close: () => new Promise((r) => { for (const s of socks) s.destroy(); server.close(r); }) })));
}

function roundTrip(url, text) {
  return new Promise((resolve, reject) => {
    const ws = new MiniWS(url);
    const bail = setTimeout(() => reject(new Error('timeout')), 5000);
    ws.onopen = () => ws.send(text);
    ws.onmessage = (m) => { clearTimeout(bail); resolve({ ws, data: m.data }); };
    ws.onerror = () => { clearTimeout(bail); reject(new Error('socket error')); };
  });
}

test('handshake, masked send and echo (CDP-shaped JSON)', async () => {
  const { seen, url, close } = await serve();
  const msg = JSON.stringify({ id: 1, method: 'Runtime.evaluate', params: { expression: '1+1' } });
  const { ws, data } = await roundTrip(url, msg);
  assert.equal(data, 'echo:' + msg);
  assert.deepEqual(seen.messages, [msg]);
  assert.equal(ws.readyState, 1);
  ws.close(); close();
});

test('fragmented reply is reassembled', async () => {
  const { url, close } = await serve({ fragment: true });
  const { ws, data } = await roundTrip(url, 'fragment me please');
  assert.equal(data, 'echo:fragment me please');
  ws.close(); close();
});

test('large payload both ways (127-length frames, CDP screenshots)', async () => {
  const { url, close } = await serve();
  const big = 'x'.repeat(200000);
  const { ws, data } = await roundTrip(url, big);
  assert.equal(data.length, big.length + 5);
  ws.close(); close();
});

test('ping is answered with pong; close is clean', async () => {
  const { seen, url, close } = await serve({ ping: true });
  const { ws } = await roundTrip(url, 'ping test');
  await new Promise((r) => setTimeout(r, 100));
  assert.equal(seen.pongs, 1);
  ws.close();
  await new Promise((r) => setTimeout(r, 100));
  assert.equal(seen.closed, true);
  assert.equal(ws.readyState, 3);
  close();
});

test('refused connection errors instead of hanging', async () => {
  const { url, close } = await serve();
  await close();
  const ws = new MiniWS(url);
  await new Promise((resolve, reject) => {
    const bail = setTimeout(() => reject(new Error('no error within 3s')), 3000);
    ws.onerror = () => { clearTimeout(bail); resolve(); };
    ws.onopen = () => { clearTimeout(bail); reject(new Error('opened a dead port')); };
  });
  assert.equal(ws.readyState, 3);
});

test('non-101 status with 101 in a header is refused, onclose once', async () => {
  const server = net.createServer((sock) => {
    sock.once('data', () => sock.end(
      'HTTP/1.1 404 Not Found\r\nX-Trace: abc101def\r\n\r\n'));
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const ws = new MiniWS('ws://127.0.0.1:' + server.address().port + '/x');
  let closes = 0, opened = false;
  ws.onclose = () => closes++;
  ws.onopen = () => { opened = true; };
  await new Promise((r) => setTimeout(r, 300));
  assert.equal(opened, false);
  assert.equal(ws.readyState, 3);
  assert.ok(closes <= 1);
  server.close();
});
