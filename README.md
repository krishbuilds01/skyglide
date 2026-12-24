<div align="center">

<img src="docs/cover-v3-actual-logo.png" width="720" alt="Skyglide — free hands-free voice AI agent for Mac and Windows">

# Skyglide

### Talk. It clicks. For $0.

**The free, hands-free alternative to OpenAI Skydive — for Mac and Windows.**

Say **"Hey Skyglide"** and tell your computer what to do. It clicks, types,
scrolls, drags, opens apps, browses the web, writes on your screen and
teaches you — while you never touch the mouse.

No subscription. No credit card. No weekly hour limit. Just a free Gemini
API key.

[![Download](https://img.shields.io/github/v/release/krishbuilds01/skyglide?label=Download%20free&logo=apple)](https://github.com/krishbuilds01/skyglide/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](#download)
[![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11-0078D6?logo=windows)](#download)
[![Gemini Live free tier](https://img.shields.io/badge/Gemini_Live-free_tier-4285F4?logo=googlegemini&logoColor=white)](#is-it-really-free)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Repo visits](https://hits.sh/github.com/krishbuilds01/skyglide.svg?style=flat-square&label=visits&color=0a3fd6&labelColor=04165c)](https://github.com/krishbuilds01/skyglide)
[![Downloads](https://img.shields.io/github/downloads/krishbuilds01/skyglide/total?style=flat-square&label=downloads&color=0a3fd6&labelColor=04165c)](https://github.com/krishbuilds01/skyglide/releases)

> "Hey Skyglide, open YouTube and play some lofi."
> "Hey Skyglide, split Chrome into 4."
> "Hey Skyglide, show me where the export button is — don't click, teach me."

</div>

## Why Skyglide?

OpenAI's Skydive is locked behind ChatGPT Pro (from $100/month) with a few
hours a week. Skyglide gives you the same idea — a voice agent that drives
your real computer — **completely free**, on more hardware, with features
neither Skydive nor the other open-source clone has:

- 🆓 **Actually $0** — runs on the Gemini Live free tier. No plan, no card,
  no per-task model bill
- 🎙️ **True hands-free** — "Hey Skyglide" wake word, on-device. No holding
  keys down while you talk
- 🖥️ **Every computer** — Mac Apple Silicon **and Intel**, Windows
  **64-bit and 32-bit**
- ✍️ **Canvas** — writes and labels anywhere on screen, many boards at
  once, in colour; text fades after reading time
- 🧠 **It remembers** — teach it routines once; recall them by meaning,
  not exact name ("that morning thing")
- 🛡️ **Hard safety gate** — sending, paying or deleting is blocked in code
  until you tap Approve. Not a prompt. A wall.

## Features

**Talk & control**
- Wake word "Hey Skyglide" (opt-in, on-device, mic off when disconnected)
- Real-time two-way voice (`gemini-4-live`), 6 voices with ▶ preview
- Voice replies and Screen text as independent toggles — hear it, read it,
  both, or neither
- Floating type box (`Option+Shift+Space` Mac, `Alt+Shift+Space` Windows)
- Full control: click, drag, scroll, type, shortcuts, open apps, files,
  clipboard, AppleScript (Calendar, Reminders, Notes, Mail, Music)

**See & teach**
- Canvas annotations anywhere on screen, multiple at once, colours/sizes
- Guide mode: "show me / teach me / don't click" — it points and explains,
  never touches your mouse
- Highlight + label any control; reading-time fade, like a teacher's board
- Cursor colours: white, black, blue, green, red, lavender

**Fast & accurate**
- Accessibility-first (Mac) / UI Automation-first (Windows): clicks real
  named controls, not pixel guesses; screenshot only when needed
- Batched steps, diff frames (only the changed screen region is sent),
  element cache with `click_named`, verify-after-act with retry
- Browser DOM control over Chrome DevTools Protocol — exact web clicks
- Speed modes: Deliberate / Balanced / Fast
- Optional local [OmniParser](https://github.com/microsoft/OmniParser)
  grounding for icon-only buttons

**Safe & yours**
- Floating Stop button, Esc, or grab the mouse — instant stop
- Hard Approve/Cancel gate before send / pay / delete / submit / install
- Split-screen tiling: "split Chrome into 4" → quadrants
- Routines & preferences remembered on-device, found by meaning
- Free-quota meter (blue / yellow / red), one-tap updates on Mac
- Key in macOS Keychain, no server in between, **no telemetry**

## Skyglide vs Skydive vs Freefall

Honest table. Skydive is faster — it streams live video to a frontier
model. Skyglide wins on price, hardware, hands-free and features.
Freefall is a good any-model agent, but you pay for your model, hold a key
to talk, and Intel/32-bit users are left out.

| | **Skyglide** | OpenAI Skydive | Freefall |
|---|---|---|---|
| Price | **$0, free tier, no card** | ChatGPT Pro from $100/mo | Free app, **you pay model usage** |
| Weekly limit | Google free limits only | ~5 hrs/week on Pro 100 | Your API budget |
| Wake word | ✅ "Hey Skyglide", hands-free | ❌ | ❌ hold Ctrl+Space |
| Mac | ✅ Apple Silicon **+ Intel**, macOS 14+ | macOS 26+, paid plan | Apple Silicon only |
| Windows | ✅ **64-bit + 32-bit** | ✅ paid plan | Preview, 64-bit |
| Linux | ❌ | ❌ | ✅ preview |
| Voice replies + screen text toggles | ✅ independent | Screen text mainly | ❌ |
| Canvas annotations, colours | ✅ many at once | ✅ | Guide arrows |
| Guide / teach mode | ✅ | ✅ | ✅ |
| Hard approve gate (in code) | ✅ | Timed review pause | Safety gate |
| Split-screen tiling | ✅ quadrants/halves | ❌ | ❌ |
| Routines / memory | ✅ by meaning | ❌ | ❌ |
| Quota meter | ✅ blue/yellow/red | Usage meter | ❌ |
| Voice preview, cursor colours | ✅ | Pointer styles | ❌ |
| Browser DOM control | ✅ CDP | ❌ vision only | ❌ |
| Speed | Fast batches, diff frames | **Fastest — live video** | Fast, changed frames |
| Open source | ✅ MIT | ❌ closed | ✅ MIT |
| Download size | **~3 MB DMG** | ChatGPT app | ~147 MB installer |

**The verdict:** if you already pay $100+/month and want raw speed, Skydive
is the fastest. For everyone else — students, Intel Macs, 32-bit Windows,
anyone who wants hands-free without a bill — Skyglide does more, for $0.

## Download

Pick your file from [Releases](https://github.com/krishbuilds01/skyglide/releases/latest):

| Your computer | File |
|---|---|
| Mac, Apple Silicon (M1–M4) | `Skyglide-<version>-macOS-Apple-Silicon.dmg` |
| Mac, Intel | `Skyglide-<version>-macOS-Intel.dmg` |
| Windows 64-bit (most PCs) | `Skyglide-Windows-<version>-64bit.exe` |
| Windows 32-bit | `Skyglide-Windows-<version>-32bit.exe` |

**Mac:** drag Skyglide into Applications and open it. Not notarized, so
first launch: right-click → **Open**, or System Settings → Privacy &
Security → **Open Anyway**. Grant Microphone, Accessibility and Screen
Recording (one "Allow all" button), paste your free key, done.

**Windows:** portable EXE, nothing to install. SmartScreen warns because
there's no paid certificate: **More info → Run anyway**. Paste your free
key, hit Connect, talk.

**Free key (1 minute):** [aistudio.google.com/apikey](https://aistudio.google.com/apikey)
— create a key in a project with **no billing attached**, so it can never
charge you. Paste it into Skyglide only; it stays on your machine.

## Is it really free?

Yes. `gemini-4-live` is on the Gemini API free tier, and on a no-billing
project there is nothing to charge. Google's free limits apply and can
change; the in-app quota meter warns you before you hit them. On the free
tier Google may use content to improve its products, so keep passwords and
banking off screen while Skyglide runs.

The honest trade-off vs Skydive: talking is real-time, acting works from
screenshots and control lists after each batch instead of a live video
stream, so long tasks are slower. In exchange: $0, more hardware, more
features.

**"Exceeded your current quota"?** Update to the latest release first —
early builds hit a free-tier quirk that is now fixed. If it persists,
check your project's limits in [AI Studio](https://aistudio.google.com).

## Optional: OmniParser icon grounding

For icon-only buttons with no name (a video Like button), Skyglide can use
Microsoft's free [OmniParser](https://github.com/microsoft/OmniParser)
running locally. Nothing is bundled or downloaded by Skyglide. Run a small
server on `http://127.0.0.1:8000/parse` accepting
`{"image": "<base64 jpeg>"}` and returning
`{"elements": [{"label": "Like", "x": 0.21, "y": 0.83}]}` and Skyglide
picks it up automatically on Mac and Windows. Without it, everything else
works as before.

## Development

Native Swift (Mac) + Electron (Windows), no third-party dependencies on Mac.

```sh
swift test                    # tests
./scripts/build.sh            # build + install (Mac)
./scripts/make-dmg.sh arm64   # Apple Silicon DMG (x86_64 for Intel)
```

## Credits & license

Forked from [Spacedive](https://github.com/abuzar0013/spacedive) by Abuzar
Akhtar (MIT, see [LICENSE](LICENSE) and [NOTICE](NOTICE)), then rebuilt
with batched steps, accessibility-first observation, canvas annotations,
guide mode, hard confirm gate, split-screen tiling, routines, diff frames
and a full Windows version.

MIT licensed. Not affiliated with OpenAI, Google or Freefall — Skyglide is
an independent open-source alternative to Skydive.

**⭐ If Skyglide saves you $100/month, star the repo — it helps other
people find the free one.**
