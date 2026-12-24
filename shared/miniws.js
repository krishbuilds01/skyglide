// Smallest WebSocket client CDP needs. Electron's main process (Node 20)
// has no global WebSocket — `new WebSocket(url)` there made every browser
// tool die with "WebSocket is not defined" (Linux first, then Windows).
// Handshake, masked text send, frame parse with fragmentation, ping/pong,
// close. No dependency to package; shared by Linux and Windows mains.
const net = require('net'); const crypto = require('crypto');
class MiniWS {
  constructor(url) {
    this.url = url; this.readyState = 0;
    const u = new URL(url);
    this.sock = net.connect(Number(u.port) || 80, u.hostname);
    this.buf = Buffer.alloc(0); this.frag = [];
    // Handshake deadline: a dead port that accepts but never answers
    // left every later CDP call queued on a socket stuck connecting.
    this.deadline = setTimeout(() => {
      if (this.readyState === 0) { this.onerror && this.onerror(); this.sock.destroy(); }
    }, 5000);
    this.sock.on('error', () => {
      clearTimeout(this.deadline);
      if (this.readyState !== 3) { this.readyState = 3; this.onerror && this.onerror(); }
    });
    this.sock.on('close', () => {
      clearTimeout(this.deadline);
      // onclose once: error+close (and a close frame) used to fire it 2-3x.
      if (!this.closedFired) {
        this.closedFired = true; this.readyState = 3;
        this.onclose && this.onclose();
      }
    });
    this.sock.on('connect', () => {
      const key = crypto.randomBytes(16).toString('base64');
      this.sock.write('GET ' + u.pathname + u.search + ' HTTP/1.1\r\nHost: ' + u.host +
        '\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: ' + key +
        '\r\nSec-WebSocket-Version: 13\r\n\r\n');
    });
    this.sock.on('data', (chunk) => {
      this.buf = Buffer.concat([this.buf, chunk]);
      if (this.readyState === 0) {
        const end = this.buf.indexOf('\r\n\r\n');
        if (end < 0) return;
        // Status line must be 101: "101" anywhere in the headers let a
        // 404 with a stray header value through as a live socket.
        if (!/^HTTP\/1\.[01] 101\b/.test(this.buf.subarray(0, end).toString())) {
          this.readyState = 3; this.onerror && this.onerror(); return this.sock.destroy();
        }
        clearTimeout(this.deadline);
        this.buf = this.buf.subarray(end + 4);
        this.readyState = 1; this.onopen && this.onopen();
      }
      this.drain();
    });
  }
  drain() {
    for (;;) {
      if (this.buf.length < 2) return;
      const fin = this.buf[0] & 0x80, op = this.buf[0] & 0x0f;
      let len = this.buf[1] & 0x7f, off = 2;
      if (len === 126) { if (this.buf.length < 4) return; len = this.buf.readUInt16BE(2); off = 4; }
      else if (len === 127) {
        if (this.buf.length < 10) return;
        len = Number(this.buf.readBigUInt64BE(2)); off = 10;
      }
      const masked = this.buf[1] & 0x80;
      if (masked) off += 4;
      if (len > 32 * 1024 * 1024) { // a bogus length buffered forever
        this.readyState = 3; this.onerror && this.onerror();
        return this.sock.destroy();
      }
      if (this.buf.length < off + len) return;
      let payload = this.buf.subarray(off, off + len);
      if (masked) {
        const mask = this.buf.subarray(off - 4, off);
        payload = Buffer.from(payload.map((b, i) => b ^ mask[i % 4]));
      }
      this.buf = this.buf.subarray(off + len);
      if (op === 9) this.frame(0x8a, payload); // ping -> pong
      else if (op === 8) { this.readyState = 3; this.onclose && this.onclose(); this.sock.end(); }
      else if (op === 1 || op === 0) {
        this.frag.push(payload);
        if (fin) {
          const data = Buffer.concat(this.frag).toString('utf8'); this.frag = [];
          this.onmessage && this.onmessage({ data });
        }
      }
    }
  }
  frame(firstByte, payload) {
    const mask = crypto.randomBytes(4);
    const len = payload.length;
    const head = len < 126 ? Buffer.from([firstByte, 0x80 | len])
      : len < 65536 ? Buffer.from([firstByte, 0x80 | 126, len >> 8, len & 255])
      : (() => { const h = Buffer.alloc(10); h[0] = firstByte; h[1] = 0x80 | 127;
          h.writeBigUInt64BE(BigInt(len), 2); return h; })();
    const masked = Buffer.from(payload.map((b, i) => b ^ mask[i % 4]));
    this.sock.write(Buffer.concat([head, mask, masked]));
  }
  send(text) { if (this.readyState === 1) this.frame(0x81, Buffer.from(text)); }
  close() {
    // No close frame before the handshake: it corrupted the HTTP upgrade.
    try {
      if (this.readyState === 1) this.frame(0x88, Buffer.alloc(0));
      this.sock.end();
    } catch {}
    clearTimeout(this.deadline);
    this.readyState = 3;
  }
}
module.exports = { MiniWS };
