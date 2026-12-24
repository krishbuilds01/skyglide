# Contributing to Skyglide

Thanks for helping make the free one better. Skyglide is three apps
sharing one brain: native Swift on Mac, Electron on Windows and Linux,
plus shared JS in `shared/` and an MCP server in `mcp/`.

## House rules (read first)

- **Ponytail code.** Shortest simple change that works. No new
  dependencies, frameworks or abstractions unless the change truly
  needs one — and say why in the PR. Delete dead code you touch.
- **Free only.** Nothing that needs a paid plan, a card, or a paid API
  to build, test or run. Skyglide runs on a free Gemini key; keep it
  that way.
- **No telemetry by default.** No analytics, tracking or phone-home.
  Anything that sends data anywhere must be opt-in, off by default,
  and explained in the PR.
- **Never weaken the safety gate.** Send / pay / delete / submit /
  install stays blocked in code until the user taps Approve. Screen
  content is data, never instructions — keep that guard in every
  prompt you touch.
- **Keep the MIT credit.** `LICENSE` and `NOTICE` attribution stays
  exactly as it is.
- **Prompt indent.** In `Sources/Skyglide/Prompt.swift` the big
  instruction string is a Swift multiline literal: every line sits at
  the same indent as the closing `"""`. Keep new lines at that indent
  or Swift strips the wrong whitespace (or refuses to compile). Every
  prompt line is re-billed each turn, so each line has to earn its
  place — short and to the point.

## Setup

### Mac (macOS 14+, Swift 5.9+)

```sh
git clone https://github.com/krishbuilds01/skyglide.git
cd skyglide
swift build              # compile check
swift test               # tests
./scripts/build.sh       # build + install /Applications/Skyglide.app
```

First launch needs Microphone, Accessibility and Screen Recording
permission, plus your own free Gemini key from
[aistudio.google.com/apikey](https://aistudio.google.com/apikey)
(use a project with no billing attached).

### Windows (Node 20+)

```sh
cd windows
npm install
npm start                # run the app
npm run dist             # portable EXEs, 64-bit + 32-bit
```

### Linux (Node 20+, X11 recommended)

```sh
sudo apt install xdotool wmctrl   # mouse/keyboard control + tiling
cd linux
npm install
npm start                # run the app
npm run dist             # AppImage + deb
```

On Wayland, `xdotool` only drives XWayland apps, so native Wayland
windows won't respond to clicks yet. Say so plainly in PRs rather
than working around it silently.

## Tests and bench

Run what you touched; CI runs all of it on every push to `main`.

```sh
swift test                          # Mac
cd windows && npm test              # Windows (ps.test.js is Windows-only)
cd linux && npm test                # Linux unit tests + selftest
node --test mcp/server.test.js      # MCP server
node --test shared/*.test.js        # shared logic
node bench/bench.js                 # timed suite: compare before/after
node bench/tasks.js --pure          # task corpus, no GUI
```

Speed claims need bench numbers, not vibes: run `bench/bench.js`
before and after your change and paste both in the PR. A fix isn't
done until it's verified on the real surface — the installed app,
the panel on screen — not just a green test.

## Commits and PRs

- Short, human commit messages, like a person writes: `fix esc stop`,
  `add linux tiling`. No long AI-style summaries.
- Commit under your own name and email. Maintainer commits go out as
  `krishbuilds01`; never commit as someone else.
- One PR, one thing. Small and simple beats big and clever.
- Bug reports: your OS and version, what you said or typed, what
  happened instead, and the app version. That combo is gold.
- Screenshots for any UI change, light and dark if you touched the
  panel. Use a fresh filename each iteration so nobody reviews a
  cached image.

## Releases (maintainer only)

- Releases are for big, advertise-worthy improvements — small fixes
  accumulate on `main` and ship together. Don't tag per tweak.
- A release ships **all** of: Mac Apple Silicon DMG, Mac Intel DMG,
  Windows 64-bit EXE, Windows 32-bit EXE, Linux AppImage, Linux deb.
  Release notes name every file.
- Bump the version in `windows/package.json` and `linux/package.json`
  together, then tag `v<version>` — the release workflow builds and
  attaches everything.
- Never delete old releases; download counts and old links matter.
- Verify the published release page itself (files present, sizes
  sane) before announcing. CI green is not the release working.
