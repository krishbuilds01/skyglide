// Skyglide anonymous counter — tiny Cloudflare Worker (free tier is plenty).
// Contract: see README.md in this folder. In short:
//   POST /ping  {install_id, platform, arch, app_version, os_version}
//   GET  /stats (Authorization: Bearer <STATS_TOKEN>) -> aggregate counts
// Country comes from Cloudflare's request.cf.country (derived from the IP
// at the edge). The IP is never read into storage or logs here. The raw
// install_id is never stored either: only a salted SHA-256 of it, kept
// 48 h, so one device counts once per day and cannot be recognised later.
const PLATFORMS = ['macos', 'windows', 'linux'];
const FIELDS = ['install_id', 'platform', 'arch', 'app_version', 'os_version'];
const clean = (v, max) => typeof v === 'string' && v.length > 0 && v.length <= max &&
  /^[A-Za-z0-9._+-]+$/.test(v);

async function seenKey(env, day, installId) {
  const data = new TextEncoder().encode((env.COUNTER_SALT || '') + ':' + day + ':' + installId);
  const hash = await crypto.subtle.digest('SHA-256', data);
  const hex = [...new Uint8Array(hash)].map((b) => b.toString(16).padStart(2, '0')).join('');
  return 'seen:' + day + ':' + hex;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === '/ping' && request.method === 'POST') {
      let body;
      try { body = await request.json(); } catch { return new Response('bad json', { status: 400 }); }
      const keys = Object.keys(body || {}).sort();
      if (JSON.stringify(keys) !== JSON.stringify([...FIELDS].sort()) ||
          !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(body.install_id || '') ||
          !PLATFORMS.includes(body.platform) ||
          !clean(body.arch, 16) || !clean(body.app_version, 16) || !clean(body.os_version, 32))
        return new Response('bad payload', { status: 400 });
      const day = new Date().toISOString().slice(0, 10);
      const seen = await seenKey(env, day, body.install_id);
      if (await env.COUNTER.get(seen)) return new Response(null, { status: 204 });
      await env.COUNTER.put(seen, '1', { expirationTtl: 48 * 60 * 60 });
      const country = (request.cf && request.cf.country) || 'XX';
      const key = ['count', day, body.platform, body.arch, body.app_version,
        body.os_version, country].join(':');
      const n = parseInt(await env.COUNTER.get(key) || '0', 10);
      await env.COUNTER.put(key, String(n + 1));
      return new Response(null, { status: 204 });
    }
    if (url.pathname === '/stats' && request.method === 'GET') {
      if (!env.STATS_TOKEN ||
          request.headers.get('Authorization') !== 'Bearer ' + env.STATS_TOKEN)
        return new Response('unauthorized', { status: 401 });
      const counts = {};
      let cursor;
      do {
        const page = await env.COUNTER.list({ prefix: 'count:', cursor });
        for (const k of page.keys) counts[k.name] = parseInt(await env.COUNTER.get(k.name) || '0', 10);
        cursor = page.list_complete ? null : page.cursor;
      } while (cursor);
      return Response.json(counts);
    }
    return new Response('not found', { status: 404 });
  },
};
