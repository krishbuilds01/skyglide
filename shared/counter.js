// Opt-in anonymous usage counter, shared by Linux/Windows (Mac mirrors this
// in Counter.swift). OFF by default. Nothing is sent unless the user turns
// on "Share anonymous usage stats" AND an endpoint is configured below.
// Payload is exactly {install_id, platform, arch, app_version, os_version}:
// a random ID created only when the toggle is turned on and deleted when it
// is turned off (turning it back on starts a fresh ID). The server derives
// the country from the request IP and never stores the IP. No name, email,
// API key, screen, voice, location or serials — ever.
// Set COUNTER_URL to the deployed docs/counter/ Worker URL to enable pings;
// while it is empty the app never pings, toggle or not. The
// SKYGLIDE_COUNTER_URL env var overrides it (self-hosting, tests).
const fs = require('fs');
const path = require('path');
const { randomUUID } = require('crypto');

const COUNTER_URL = '';
const DAY_MS = 24 * 60 * 60 * 1000;
// Shown verbatim under the toggle on every platform. Keep it exact.
const DETAIL = 'Once a day: random install ID, platform, arch, app version, ' +
  'OS version. Country from IP; IP not stored.';

// https only, so the ID never travels in clear text. Plain http is allowed
// for a loopback mock in tests and nowhere else.
function validEndpoint(url) {
  try {
    const u = new URL(String(url || ''));
    if (u.protocol === 'https:') return u.href;
    if (u.protocol === 'http:' && ['127.0.0.1', 'localhost'].includes(u.hostname))
      return u.href;
  } catch {}
  return '';
}

function createCounter(opts) {
  const file = opts.file;
  const endpoint = () => validEndpoint(
    process.env.SKYGLIDE_COUNTER_URL || opts.endpoint || COUNTER_URL);
  const now = opts.now || (() => Date.now());
  const fetchFn = opts.fetchFn || ((...a) => fetch(...a));

  function load() {
    try {
      const s = JSON.parse(fs.readFileSync(file, 'utf8'));
      return { enabled: !!s.enabled, install_id: s.install_id || null,
        last_ping: s.last_ping || 0 };
    } catch { return { enabled: false, install_id: null, last_ping: 0 }; }
  }
  function save(s) {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, JSON.stringify(s), { mode: 0o600 });
  }

  // The exact body that goes on the wire. Nothing else, in this order.
  function payload(s) {
    return {
      install_id: s.install_id,
      platform: opts.platform,
      arch: opts.arch,
      app_version: opts.appVersion,
      os_version: opts.osVersion,
    };
  }

  return {
    detail: DETAIL,
    enabled: () => load().enabled,
    // Turning on creates the random ID (only then); turning off deletes it
    // and the last-ping mark, so a later turn-on is a brand-new install.
    setEnabled(on) {
      const s = load();
      if (on) {
        s.enabled = true;
        if (!s.install_id) s.install_id = (opts.randomUUID || randomUUID)();
      } else {
        s.enabled = false; s.install_id = null; s.last_ping = 0;
      }
      save(s);
      return s.enabled;
    },
    // Ping at most once a day, only when opted in and an endpoint is set.
    // last_ping moves only on success, so offline days retry next launch.
    async maybePing() {
      const s = load();
      if (!s.enabled || !s.install_id) return { sent: false, reason: 'off' };
      const url = endpoint();
      if (!url) return { sent: false, reason: 'no endpoint' };
      if (now() - s.last_ping < DAY_MS) return { sent: false, reason: 'not due' };
      try {
        const r = await fetchFn(url, {
          method: 'POST',
          signal: AbortSignal.timeout(5000),
          headers: { 'Content-Type': 'application/json',
            // Explicit, so the HTTP stack's default agent string cannot
            // add OS details beyond the payload above.
            'User-Agent': 'Skyglide/' + opts.appVersion },
          body: JSON.stringify(payload(s)),
        });
        if (!r.ok) return { sent: false, reason: 'server ' + r.status };
      } catch (e) { return { sent: false, reason: String(e.message || e) }; }
      s.last_ping = now();
      save(s);
      return { sent: true };
    },
  };
}

module.exports = { createCounter, validEndpoint, DETAIL, COUNTER_URL };
