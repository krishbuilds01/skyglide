<div align="center">

<img src="docs/readme-header.png" width="100%" alt="Skyglide">

**Free, open-source voice control for your computer. Talk and Skyglide clicks, types and opens apps on your Mac. Powered by Gemini Live free tier. A free alternative to OpenAI Skydive.**

Say **"Hey Skyglide"** and tell your computer what to do. It clicks, types,
scrolls, drags, opens apps, browses the web, writes on your screen and
teaches you — while you never touch the mouse.

No subscription. No credit card. Just a free Gemini API key — Google's
free-tier limits apply (see FAQ), but there is no Skyglide bill, ever.

<a href="#download"><img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple&style=flat-square" height="28" alt="macOS 14+"></a> <a href="#faq"><img src="https://img.shields.io/badge/Gemini_Live-free_tier-4285F4?logo=googlegemini&logoColor=white&style=flat-square" height="28" alt="Gemini Live free tier"></a> <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green.svg?style=flat-square" height="28" alt="License: MIT"></a> <a href="https://github.com/krishbuilds01/skyglide"><img src="https://hits.sh/github.com/krishbuilds01/skyglide.svg?style=flat-square&label=visits&color=0a3fd6&labelColor=04165c" height="28" alt="Repo visits"></a> <a href="https://github.com/krishbuilds01/skyglide/releases"><img src="https://img.shields.io/github/downloads/krishbuilds01/skyglide/total?label=downloads&color=0a3fd6&labelColor=04165c&style=flat-square" height="28" alt="Downloads"></a>





https://github.com/user-attachments/assets/9266c27d-2ab9-484c-92af-d806f9ce5720





</div>

## Why Skyglide?

Skydive is locked behind ChatGPT Pro with limited hours. Skyglide is the
same idea — a voice agent that drives your real Mac — **free**, with
more features.

- **Actually $0** — Gemini Live free tier, no card, no model bill
- **True hands-free** — "Hey Skyglide" wake word, mic off when disconnected
- **Always listening while connected** — talk over it any time, even mid-task; reconnects queue your voice instead of dropping it
- **Every Mac** — Apple Silicon + Intel, macOS 14+
- **Canvas + guide mode** — writes on screen, teaches without clicking
- **Hard safety gate** — send/pay/delete waits for your Approve tap

**Skydive wins the speed. Skyglide wins the features.** Skydive streams
live video, so it reacts faster. Skyglide does more for $0: wake word,
Intel Mac, local LLM, tiling, routines, and a hard approve gate.

## Features

- Voice + screen-text toggles, 6 voices with preview, cursor colours
- Click, type, scroll, drag, open apps, browser, tiling, volume, screenshot file
- Routines remembered by meaning, scheduled routines, history + undo
- Speed modes Balanced / Fast, Esc / Stop button / grab mouse to stop
- Local LLM typed mode (Ollama, offline) on your Mac
- Optional local OmniParser grounding, MCP server

## Download

**[⬇ Latest release](https://github.com/krishbuilds01/skyglide/releases/latest)**

| Your computer | File |
|---|---|
| Mac Apple Silicon | `Skyglide-<version>-macOS-Apple-Silicon.dmg` |
| Mac Intel | `Skyglide-<version>-macOS-Intel.dmg` |

Drag to Applications, right-click → **Open** first time, grant
Mic + Accessibility + Screen Recording, paste free key.

**Free key (1 min):** [aistudio.google.com/apikey](https://aistudio.google.com/apikey)
— use a project with **no billing attached**. Key stays on your machine,
encrypted in your Mac Keychain.

**Local LLM:** panel Brain → Local LLM / Hybrid, Ollama at
`http://127.0.0.1:11434`, vision model like `qwen2.5vl`. Offline, no key,
slower than Gemini — honest trade.

## Type or speak

Press **Option+Shift+Space** anywhere on your Mac — type a command, or
just talk. The mic is on, so speaking works too.

<img src="docs/type-or-speak.png" width="100%" alt="Type or speak: Option+Shift+Space command bar">

## Say this

- "Hey Skyglide, open YouTube and play some lofi"
- "Split Chrome into 4"
- "Show me where Export is — don't click, teach me"
- "Every weekday at 9, run my morning routine"
- "Undo that" / "Stop"

## Privacy

No Skyglide server, no telemetry. While connected, your mic streams
continuously to Google with your key (that's how it hears you barge in
mid-sentence), plus screenshots when it looks; free-tier content may
improve Google products, so keep passwords/banking off screen.
Disconnect (Esc twice / Stop) and the mic is off, unless you turned the
wake word on — that listens on-device only. Local LLM mode never leaves
your machine.

## FAQ

**Really free?** Yes, free tier + no-billing project. Google limits apply.
**How much free use a day?** Roughly ~20 Gemini Live sessions a day on
the free tier, approximately — that's Google's published free Live
limit, it varies by model and project, and Google can change it, so
treat it as a guide, not a guarantee. A session is one connection:
Skyglide auto-reconnects and resumes about every 10 minutes, and each
reconnect can count as a new session start, so one long connected
stretch uses several. Your exact limits are in AI Studio under rate
limits for your project. When the day's free quota runs out, Skyglide
says so and stops; typed local-LLM mode still works offline.
**Mac warning?** Not notarized — right-click → Open, or Open Anyway.
**Offline?** Typed local-LLM mode yes; voice needs internet.
**OpenAI's Skydive?** No — independent, not affiliated with OpenAI/Google.

## Contributing

Open source, contributions welcome — [CONTRIBUTING.md](CONTRIBUTING.md) ·
[SECURITY.md](SECURITY.md)

## Credits & license

Forked from [Spacedive](https://github.com/abuzar0013/spacedive) by Abuzar
Akhtar (MIT, [LICENSE](LICENSE), [NOTICE](NOTICE)), then rebuilt and
extended. MIT licensed.

**⭐ Star the repo if Skyglide saves you $100/month.**

<sub>Free Skydive alternative · voice computer control for Mac · Gemini Live free tier · open source MIT</sub>
