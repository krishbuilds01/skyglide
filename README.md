<div align="center">

<img src="docs/cover-v3-actual-logo.png" width="720" alt="Skyglide — free hands-free voice AI agent for Mac and Windows">

# Skyglide

**A free, hands-free alternative to OpenAI Skydive for Mac and Windows.**

Say **"Hey Skyglide"**, tell your computer what to do, and this open-source voice AI
agent clicks, types, scrolls, drags and opens apps for you — in real time,
for $0.

[![Download Mac + Windows](https://img.shields.io/github/v/release/krishbuilds01/skyglide?label=Download%20Mac%20%2B%20Windows&logo=apple)](https://github.com/krishbuilds01/skyglide/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](#requirements)
[![Gemini Live free tier](https://img.shields.io/badge/Gemini_Live-free_tier-4285F4?logo=googlegemini&logoColor=white)](#is-it-really-free)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Repo visits](https://hits.sh/github.com/krishbuilds01/skyglide.svg?style=flat-square&label=visits&color=0a3fd6&labelColor=04165c)](https://github.com/krishbuilds01/skyglide)
[![Downloads](https://img.shields.io/github/downloads/krishbuilds01/skyglide/total?style=flat-square&label=downloads&color=0a3fd6&labelColor=04165c)](https://github.com/krishbuilds01/skyglide/releases)

</div>

## What is Skyglide?

Skyglide is a native macOS voice assistant and computer-use AI agent, built
on the free tier of the Gemini Live API. OpenAI's Skydive is locked behind
paid plans with limited weekly hours — Skyglide gives you the same idea,
hands-free voice control of your computer, completely free and open source.

- **Hands-free wake word** — "Hey Skyglide" connects you; recognized on-device,
  tuned for Indian, British and American voices
- **Real-time voice AI** — natural two-way conversation (`gemini-4-live`)
- **Full Mac control** — click, drag, scroll, type, shortcuts, open apps,
  browse the web, highlight anything on screen
- **Accurate clicks** — screenshots plus the macOS accessibility control
  list, so it clicks real buttons, not guesses
- **Fast** — predictable steps are batched into one model round trip, and
  it reads the exact control list (Mac accessibility, Windows UI Automation)
  instead of a screenshot whenever it can, on both platforms
- **Voice replies / Screen text** — two independent toggles: hear answers,
  see them written on screen Skydive-style, both, or neither
- **Canvas annotations** — it writes and labels anywhere on screen, many
  boards at once, in colour; guide mode teaches without touching your mouse
- **Stop button, speed modes, quota meter** — floating Stop pill,
  Deliberate/Balanced/Fast, and a blue/yellow/red free-quota bar
- **Diff frames** — only the changed part of the screen is sent, so the
  model's view stays fresh for fewer tokens
- **Smart memory** — routines are found by meaning, not exact name
  ("that morning thing" finds your morning routine)
- **Split screen** — "split Chrome into 4" tiles windows into quadrants
- **Safe** — Esc or grabbing the mouse stops it instantly; a hard
  Approve/Cancel review blocks sending, paying or deleting until you tap,
  and it never types passwords or one-time codes
- **Private** — your API key stays in the macOS Keychain, traffic goes
  straight from your Mac to Google, no server in between, no telemetry

> "Hey Skyglide, open YouTube and play some lofi."
> "Hey Skyglide, sort my Downloads folder by date."
> "Hey Skyglide, where is the export button in this app?"

## Install on Mac

Download the **DMG for your chip** from
[Releases](https://github.com/krishbuilds01/skyglide/releases/latest) —
`macOS-Apple-Silicon` for M1–M4, `macOS-Intel` for Intel Macs — drag
Skyglide into
Applications, and open it. The app is not notarized by Apple,
so on first launch use right-click → **Open**, or
System Settings → Privacy & Security → **Open Anyway**.

Then:

1. Get a free Gemini API key at
   [aistudio.google.com/apikey](https://aistudio.google.com/apikey) — use a
   project with **no billing attached**
2. Paste the key when Skyglide asks
3. Grant **Microphone**, **Accessibility** and **Screen Recording**
4. Turn on **"Hey Skyglide" to connect** in the menu bar panel

Prefer building from source?

```sh
git clone https://github.com/krishbuilds01/skyglide.git
cd skyglide
./scripts/make-signing-cert.sh   # once
./scripts/build.sh               # installs /Applications/Skyglide.app
```

## Install on Windows

Download the **EXE for your Windows** from
[Releases](https://github.com/krishbuilds01/skyglide/releases/latest) —
`Skyglide-Windows-<version>-64bit.exe` for 64-bit Windows (most PCs), or
`-32bit.exe` for 32-bit Windows — and run it. It's portable, nothing to
install. Windows SmartScreen will warn because
the app isn't signed with a paid certificate: click **More info → Run anyway**.

Then paste your free Gemini API key in the panel and hit **Connect** — then
just talk. `Alt+Shift+Space` shows/hides the panel, `Esc` stops it. Turn on
**"Hey Skyglide" to connect** in the panel and it listens for the wake word
on-device (Windows speech recognition) while disconnected. Windows testing
and feedback are exactly what this project needs most right now.

## Requirements

- Mac: macOS 14 (Sonoma) or later — **Apple Silicon (M1–M4) and Intel**,
  one DMG per chip
- Windows: Windows 10/11, **64-bit and 32-bit** — portable EXE, no install
- Free Gemini API key (no credit card, no billing)
- Xcode Command Line Tools, only if building from source

## Is it really free?

Yes. `gemini-4-live` is on the Gemini API free tier, and on a no-billing
project there is nothing to charge. Google's free limits apply and can
change; long tasks use more of them. Note that on the free tier Google may
use your content to improve its products, so keep passwords and banking off
screen while Skyglide runs.

The honest trade-off vs Skydive: talking is real-time, but acting works from
screenshots after each batch of steps instead of a live video stream, so
long tasks are slower. In exchange, it costs nothing.

**"Exceeded your current quota"?** Update to the latest release first — early
builds hit a free-tier quirk that is now fixed. If it persists, check your
project's limits in [AI Studio](https://aistudio.google.com).

## Optional: OmniParser icon grounding

Skyglide clicks named controls exactly. For icon-only buttons with no name
(a video Like button), it can use Microsoft's free
[OmniParser](https://github.com/microsoft/OmniParser) running locally.
Nothing is bundled or downloaded by Skyglide. If you run a small server on
`http://127.0.0.1:8000/parse` that accepts `{"image": "<base64 jpeg>"}`
and returns `{"elements": [{"label": "Like", "x": 0.21, "y": 0.83}]}`,
Skyglide picks it up automatically on Mac and Windows. Without it,
everything else works as before.

## Development

Native Swift, no third-party dependencies.

```sh
swift test             # tests
./scripts/build.sh     # build + install
./scripts/make-dmg.sh arm64   # Apple Silicon DMG (x86_64 for Intel)
```

## Credits & license

Forked from [Spacedive](https://github.com/abuzar0013/spacedive) by Abuzar
Akhtar (MIT, see [LICENSE](LICENSE) and [NOTICE](NOTICE)), with speed
changes: batched steps, smaller screenshots, earlier context compression,
shorter settle waits.

MIT licensed. Not affiliated with OpenAI or Google — Skyglide is an
independent open-source alternative to Skydive.
