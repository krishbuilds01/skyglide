# Anonymous usage counter (opt-in)

Skyglide can count how many devices use it, but only for people who turn on
**Share anonymous usage stats** in the panel. It is off by default on Mac,
Windows and Linux, and the app sends nothing at all until an endpoint URL is
configured in the code (see below) — so this stays inert until the Worker
here is deployed.

## Exactly what is sent

Once a day, one POST with exactly these fields and nothing else:

```json
{
  "install_id": "random UUID, created when the toggle is turned on",
  "platform": "macos | windows | linux",
  "arch": "arm64 | x64 | ia32",
  "app_version": "1.7.1",
  "os_version": "kernel / build / macOS version"
}
```

Turning the toggle off deletes the install ID from the device; turning it
back on creates a fresh one. No name, email, API key, screen, voice,
location or hardware serials are ever sent.

The server derives the country from the request IP (Cloudflare
`request.cf.country`). The IP is never stored. The raw install ID is never
stored either — only a salted SHA-256 of it, expiring after 48 hours, so a
device counts once per day and cannot be recognised afterwards. What is
kept long-term is only aggregate counts:

```
count:2026-12-24:linux:x64:1.7.1:6.8.0:IN  ->  42
```

## Endpoint contract

- `POST /ping` — body as above, exactly those five fields. `204` on success
  (including an already-counted device), `400` on anything else.
- `GET /stats` — header `Authorization: Bearer <STATS_TOKEN>`, returns the
  aggregate counts as JSON. `401` without the token.

## Deploy it (free)

Cloudflare Workers + KV free tiers cover this easily (one tiny request per
opted-in device per day).

```sh
cd docs/counter
npx wrangler kv namespace create COUNTER   # paste the id into wrangler.toml
npx wrangler secret put STATS_TOKEN        # pick a long random token
npx wrangler secret put COUNTER_SALT       # another long random string
npx wrangler deploy
```

Then point the app at it: set `COUNTER_URL` in `shared/counter.js` and
`Counter.endpoint` in `Sources/Skyglide/Counter.swift` to
`https://<worker-name>.<your-subdomain>.workers.dev/ping`, and ship a
release. For a quick test without a release, launch with
`SKYGLIDE_COUNTER_URL=https://.../ping` in the environment.

Read the numbers:

```sh
curl -H "Authorization: Bearer <STATS_TOKEN>" https://<worker>/stats
```
