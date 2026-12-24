<div align="center">

<img src="docs/readme-header.png" width="100%" alt="Skyglide">

**The free, hands-free alternative to OpenAI Skydive — for Mac, Windows and Linux.**

Say **"Hey Skyglide"** and tell your computer what to do. It clicks, types,
scrolls, drags, opens apps, browses the web, writes on your screen and
teaches you — while you never touch the mouse.

No subscription. No credit card. No weekly hour limit. Just a free Gemini
API key.

<a href="https://github.com/krishbuilds01/skyglide/releases/latest"><img src="https://img.shields.io/github/v/release/krishbuilds01/skyglide?label=Download%20free&logo=apple&style=flat-square" height="18" alt="Download"></a>
<a href="#download"><img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple&style=flat-square" height="18" alt="macOS 14+"></a>
<a href="#download"><img src="https://img.shields.io/badge/Windows-10%2F11-0078D6?logo=windows&style=flat-square" height="18" alt="Windows 10/11"></a>
<a href="#download"><img src="https://img.shields.io/badge/Linux-AppImage%20%2B%20deb-FCC624?logo=linux&logoColor=black&style=flat-square" height="18" alt="Linux"></a>
<a href="#is-it-really-free"><img src="https://img.shields.io/badge/Gemini_Live-free_tier-4285F4?logo=googlegemini&logoColor=white&style=flat-square" height="18" alt="Gemini Live free tier"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green.svg?style=flat-square" height="18" alt="License: MIT"></a>
<a href="https://github.com/krishbuilds01/skyglide"><img src="https://hits.sh/github.com/krishbuilds01/skyglide.svg?style=flat-square&label=visits&color=0a3fd6&labelColor=04165c" height="18" alt="Repo visits"></a>
<a href="https://github.com/krishbuilds01/skyglide/releases"><img src="https://img.shields.io/github/downloads/krishbuilds01/skyglide/total?label=downloads&color=0a3fd6&labelColor=04165c&style=flat-square" height="18" alt="Downloads"></a>

> "Hey Skyglide, open YouTube and play some lofi."
> "Hey Skyglide, split Chrome into 4."
> "Hey Skyglide, show me where the export button is — don't click, teach me."

</div>

## Why Skyglide?

OpenAI's Skydive is locked behind ChatGPT Pro (from $100/month) with a few
hours a week. Skyglide gives you the same idea — a voice agent that drives
your real computer — **completely free**, on more hardware, with features
Skydive does not have:

- 🆓 **Actually $0** — runs on the Gemini Live free tier. No plan, no card,
  no per-task model bill
- 🎙️ **True hands-free** — "Hey Skyglide" wake word, on-device. No holding
  keys down while you talk
- 🖥️ **Every computer** — Mac Apple Silicon **and Intel**, Windows
  **64-bit and 32-bit**, and **Linux** (AppImage + deb)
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
  (loads once, then plays instantly)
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
- Speed modes: Balanced / Fast
- Optional local [OmniParser](https://github.com/microsoft/OmniParser)
  grounding for icon-only buttons

**Safe & yours**
- Floating Stop button, Esc, or grab the mouse — instant stop
- Hard Approve/Cancel gate before send / pay / delete / submit / install
- Split-screen tiling: "split Chrome into 4" → quadrants
- Routines & preferences remembered on-device, found by meaning
- Scheduled routines: "every weekday at 9, run my morning routine"
  (daily / weekdays / weekly / every 2h / in 30m, on-device)
- Task history with undo: "what did you just do?" / "undo that" —
  clipboard, routines and typed text reverse; clicks honestly don't
- Region zoom: "what does that small text say?" crops and upscales
  just that part of the screen instead of a bigger screenshot
- Demo mode: a safe scripted tour on your screen, touches nothing
- File tools on every platform: list/find/move/trash/read directly,
  never overwrites, trash is recoverable and undoable
- Local LLM hybrid on Mac, Windows + Linux: typed mode via Ollama or any
  OpenAI-compatible server — offline, no key (see below)
- One-tap updates on Mac
- Key in macOS Keychain, no server in between, **no telemetry**

## Skyglide vs Skydive

**Skydive wins the speed. Skyglide wins the features. Here's why.**

Skydive streams live video to a frontier model, so it reacts faster than
any screenshot-based agent — including this one. But it costs $100+/month,
caps your hours, and stops there. Skyglide does more, on more computers,
for $0:

| | **Skyglide** | OpenAI Skydive |
|---|---|---|
| Price | **$0, free tier, no card** | ChatGPT Pro from $100/mo |
| Weekly limit | Google free limits only | ~5 hrs/week on Pro 100 |
| Wake word | ✅ "Hey Skyglide", hands-free | ❌ |
| Mac | ✅ Apple Silicon **+ Intel**, macOS 14+ | macOS 26+, paid plan |
| Windows | ✅ **64-bit + 32-bit** | ✅ paid plan |
| Linux | ✅ AppImage + deb | ❌ |
| Local LLM (offline, typed) | ✅ Ollama / OpenAI-compatible | ❌ |
| Voice replies + screen text toggles | ✅ independent | Screen text mainly |
| Canvas annotations, colours | ✅ many at once | ✅ |
| Guide / teach mode | ✅ | ✅ |
| Hard approve gate (in code) | ✅ | Timed review pause |
| Split-screen tiling | ✅ quadrants/halves | ❌ |
| Routines / memory | ✅ by meaning | ❌ |
| Voice preview, cursor colours | ✅ | Pointer styles |
| Browser DOM control | ✅ CDP, exact clicks | ❌ vision only |
| Speed | Fast batches, diff frames | **Fastest — live video** |
| Open source | ✅ MIT | ❌ closed |
| Download size | **~3 MB DMG** | ChatGPT app |

**The verdict:** if you already pay $100+/month and want raw speed, Skydive
is the fastest. For everyone else — students, Intel Macs, 32-bit Windows,
anyone who wants hands-free without a bill — Skyglide wins on features,
and it's free.

## Download

Pick your file from [Releases](https://github.com/krishbuilds01/skyglide/releases/latest):

| Your computer | File |
|---|---|
| Mac, Apple Silicon (M1–M4) | `Skyglide-<version>-macOS-Apple-Silicon.dmg` |
| Mac, Intel | `Skyglide-<version>-macOS-Intel.dmg` |
| Windows 64-bit (most PCs) | `Skyglide-Windows-<version>-64bit.exe` |
| Windows 32-bit | `Skyglide-Windows-<version>-32bit.exe` |
| Linux x86_64 (any distro) | `Skyglide-Linux-<version>-x86_64.AppImage` |
| Linux Debian/Ubuntu | `Skyglide-Linux-<version>-amd64.deb` |

**Mac:** drag Skyglide into Applications and open it. Not notarized, so
first launch: right-click → **Open**, or System Settings → Privacy &
Security → **Open Anyway**. Grant Microphone, Accessibility and Screen
Recording (one "Allow all" button), paste your free key, done.

**Windows:** portable EXE, nothing to install. SmartScreen warns because
there's no paid certificate: **More info → Run anyway**. Paste your free
key, hit Connect, talk.

**Linux (preview):** AppImage (`chmod +x` then run) or the `.deb`.
Mouse/keyboard control needs `xdotool` and tiling needs `wmctrl`
(`sudo apt install xdotool wmctrl`; the deb pulls them in). Best on an
**X11 session** — on Wayland, xdotool only drives XWayland apps, so native
Wayland windows won't respond to clicks yet. No wake word on Linux yet;
use Connect or `Alt+Shift+Space` to type.

**Local LLM hybrid (Mac, Windows + Linux):** pick the brain in the panel — Gemini Live
(voice), Local LLM (typed), or Hybrid (talk to Gemini, type for the local
model). Local talks to [Ollama](https://ollama.com) at
`http://127.0.0.1:11434` or any OpenAI-compatible server; use a vision
model like `qwen2.5vl` or `llama3.2-vision` so it can see the screen.
Nothing is downloaded by Skyglide, and local mode never leaves your
machine — no key, no quota, works offline. It is slower and dumber than
Gemini Live; that's the honest trade.

**Free key (1 minute):** [aistudio.google.com/apikey](https://aistudio.google.com/apikey)
— create a key in a project with **no billing attached**, so it can never
charge you. Paste it into Skyglide only; it stays on your machine,
encrypted at rest (macOS Keychain, Windows DPAPI, Linux keyring).

## Is it really free?

Yes. `gemini-4-live` is on the Gemini API free tier, and on a no-billing
project there is nothing to charge. Google's free limits apply and can
change. On the free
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

## Optional: local speech (offline ears and voice)

Prefer no cloud at all for dictation and spoken replies? Run
[whisper.cpp](https://github.com/ggml-org/whisper.cpp) (75 MB `tiny.en`
model, ~170 MB RAM) and [Piper](https://github.com/rhasspy/piper)
(61 MB voice) behind a tiny server on `http://127.0.0.1:8010`, turn on
**Local speech** in the panel (Windows/Linux, off by default) and
**Dictate** transcribes on-device while local replies are spoken back —
same pattern as OmniParser above, nothing bundled or downloaded. Setup,
measured speeds and the honest
accuracy limits: [docs/local-speech.md](docs/local-speech.md).

## MCP server: give any AI agent Skyglide's hands

`mcp/server.js` is a zero-dependency [MCP](https://modelcontextprotocol.io)
server (stdio) with six tools — `screenshot`, `observe` (screenshot +
active window), `click`, `type`, `scroll` and `hotkey` (coordinates
0–999, same as the app) —
so Claude Code, Cursor or any MCP client can see and drive your computer
on Mac, Windows and Linux. Add it to your client's MCP config:

```json
{ "mcpServers": { "skyglide": {
  "command": "node", "args": ["/path/to/skyglide/mcp/server.js"] } } }
```

Linux needs `xdotool` plus a screenshot tool (`grim` on Wayland, `scrot`
on X11, or ffmpeg). Mac needs Accessibility + Screen Recording permission
for the app running the server. ⚠️ Whoever can call these tools can click
and type as you — only connect clients you trust.

## Type or speak

![The Skyglide type box: type a task, or just talk](docs/type-or-speak.png)

Two ways to give Skyglide a task, whichever suits the moment:

- **Speak** — hit **Connect** and talk, or turn on the **"Hey Skyglide"**
  wake word (Mac/Windows, opt-in) and just say it hands-free. The mic is
  off while disconnected unless the wake word is on.
- **Type** — press **`Option+Shift+Space`** on Mac or
  **`Alt+Shift+Space`** on Windows/Linux and a floating type box appears
  over whatever you're doing. Type the task, hit Return, done. Handy in a
  quiet room, for exact text (names, URLs, code), or with the local LLM
  brain, which is typed-only.

Either way it's the same agent: **Esc** stops it instantly, and sending,
paying or deleting still waits for your Approve tap.

## Say this

| You say | Skyglide does |
|---|---|
| "Hey Skyglide, open YouTube and play some lofi" | Opens the browser, searches, plays it |
| "Split Chrome into 4" | Tiles the window into quadrants |
| "Show me where Export is — don't click, teach me" | Guide mode: points, labels, explains |
| "Write the steps on my screen" | Canvas annotations, in colour, many at once |
| "What does that small text say?" | Region zoom: crops and upscales just that part |
| "Every weekday at 9, run my morning routine" | Scheduled routine, remembered on-device |
| "Undo that" | Reverses typed text / clipboard / file moves where possible |
| "Stop" | Stops instantly (or hit Esc, or grab the mouse) |

## Privacy, honestly

- **No Skyglide server.** The app talks directly from your computer to
  Google's Gemini API with *your* free key. Your key stays on your
  machine, encrypted at rest (macOS Keychain, Windows DPAPI, Linux
  keyring).
- **When connected, your voice and screenshots go to Google** — that's
  how the agent sees and hears. On the free tier Google may use that
  content to improve its products, so keep passwords and banking off
  screen while it runs.
- **Mic off when disconnected**, unless you turn the wake word on
  (Mac/Windows) — then it listens on-device for "Hey Skyglide" only.
- **Local LLM mode never leaves your machine** (Mac, Windows + Linux, typed):
  Ollama or any OpenAI-compatible server on localhost, works offline.
- **No telemetry.** Nothing phones home to us — there is no "us" server.

## FAQ

**Is it really free?** Yes — Gemini Live free tier, no-billing project,
nothing to charge. Google's free limits apply and can change.

**Mac says it can't verify the developer?** Skyglide isn't notarized
(that costs $99/year). Right-click → **Open**, or Privacy & Security →
**Open Anyway**, once.

**Windows SmartScreen warns?** Same reason — no paid certificate.
**More info → Run anyway**.

**Linux: Wayland? Wake word?** Best on **X11**. On Wayland, `xdotool`
only drives XWayland apps, so native Wayland windows won't respond to
clicks yet. No wake word on Linux yet — use Connect or
`Alt+Shift+Space` to type.

**Which file do I download?** See the [Download](#download) table:
Apple Silicon vs Intel DMG, Windows 64/32-bit EXE, Linux AppImage/deb.

**Can it work offline?** Typed local-LLM mode on Windows + Linux, yes.
Voice needs Gemini Live, so it needs internet.

**Is this OpenAI's Skydive?** No. Skyglide is an independent open-source
alternative, not affiliated with OpenAI or Google.

## Contributing

Issues and PRs welcome — bug reports with your OS, what you said, and
what happened instead are gold. Keep changes small and simple.
Setup, tests and house rules: [CONTRIBUTING.md](CONTRIBUTING.md).
Found a security hole? [SECURITY.md](SECURITY.md) — report it privately,
not in a public issue.

```sh
swift test                 # Mac tests
cd windows && npm test     # Windows unit tests
cd linux && npm test       # Linux unit tests + selftest
```

## Development

Native Swift (Mac) + Electron (Windows/Linux), no third-party dependencies on Mac.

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

MIT licensed. Not affiliated with OpenAI or Google — Skyglide is
an independent open-source alternative to Skydive.

**⭐ If Skyglide saves you $100/month, star the repo — it helps other
people find the free one.**

<sub>Free Skydive alternative · voice computer control · hands-free AI
agent for Mac, Windows and Linux · talk to your computer, it clicks,
types, scrolls and opens apps · Gemini Live free tier · open source MIT</sub>
