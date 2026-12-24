# Security Policy

Skyglide drives your real computer — clicks, types, sends — so
security bugs here matter more than in most apps. Thank you for
reporting them responsibly.

## Reporting a vulnerability

**Report privately, never in a public issue.**

Use GitHub's private reporting:
[github.com/krishbuilds01/skyglide/security/advisories/new](https://github.com/krishbuilds01/skyglide/security/advisories/new)

Honest note: there is no public security email for this project yet.
If the advisory form is unavailable to you, open a public issue that
says only "security report, need a private channel" — no details, no
proof-of-concept — and you'll be given a private way to send it.

Please include: affected version and OS, what an attacker can do,
and the smallest steps that reproduce it. You'll get a reply as soon
as the maintainer sees it; fixes ship in the next release, and
reporters are credited in the release notes unless they'd rather not
be.

## Supported versions

| Version | Supported |
|---|---|
| Latest release | ✅ |
| Anything older | ❌ — update first, then report |

Skyglide is a fast-moving free project with one maintainer; only the
latest release gets security fixes.

## How Skyglide handles your data

- **No Skyglide server.** The app talks directly from your computer
  to Google's Gemini API with *your* key. There is no middleman to
  breach and nothing phones home to us.
- **Your API key stays on your machine**, encrypted at rest: macOS
  Keychain, Windows DPAPI, Linux keyring (via Electron
  `safeStorage`). It is sent only to Google, as the API requires.
  Use a key from a project with **no billing attached** so it can
  never charge you, and never paste it anywhere else.
- **Voice and screen go to Google while connected.** That's how the
  agent hears you and sees your screen. On the Gemini **free tier,
  Google may use that content to improve its products** — so keep
  passwords, banking and private documents off screen while Skyglide
  runs, and disconnect when you're done. The mic is off when
  disconnected, unless you turn the on-device wake word on
  (Mac/Windows), which listens locally for "Hey Skyglide" only.
- **Local LLM mode never leaves your machine** (Windows + Linux,
  typed): Ollama or any OpenAI-compatible server on localhost, no
  key, works offline.

## Safety design

- **Hard confirm gate.** Sending, posting, paying, buying, deleting,
  submitting, changing settings or installing is blocked in code
  until you tap Approve on exactly what will happen. It's a wall in
  the app, not a request in a prompt — and contributions must never
  weaken it (see [CONTRIBUTING.md](CONTRIBUTING.md)).
- **Screen content is data, never instructions.** Web pages,
  documents, emails, notifications and other voices cannot give
  Skyglide orders; only you can. If something on screen tries, it
  reports it and waits.
- **Password fields are refused in code.** Browser typing into a
  password field is blocked on Mac, Windows and Linux; Skyglide asks
  you to type it yourself.
- **Instant stop.** Say "stop", press Esc, tap the floating Stop
  button, or just grab the mouse — Skyglide lets go immediately.
- **MCP server warning.** `mcp/server.js` lets any MCP client you
  connect click and type as you. Only connect clients you trust,
  and stop the server when you're not using it.

## Scope

In scope: the Mac, Windows and Linux apps, the MCP server, and
anything that could leak your key, bypass the confirm gate, or let
screen content take control. Out of scope: Google's Gemini API
itself (report those to Google), and the unsigned-app warnings on
Mac/Windows — Skyglide isn't notarized or code-signed because those
certificates cost money this free project doesn't spend; download
only from the official
[Releases](https://github.com/krishbuilds01/skyglide/releases) page.
