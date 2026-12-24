<div align="center">

<img src="docs/readme-header.png" width="100%" alt="Skyglide">

**The free, hands-free alternative to OpenAI Skydive — for Mac, Windows and Linux.**

Say **"Hey Skyglide"** and tell your computer what to do. It clicks, types,
scrolls, drags, opens apps, browses the web, writes on your screen and
teaches you — while you never touch the mouse.

No subscription. No credit card. No weekly hour limit. Just a free Gemini
API key.

<a href="#download"><img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple&style=flat-square" height="16" alt="macOS 14+"></a> <a href="#download"><img src="https://img.shields.io/badge/Windows-10%2F11-0078D6?logo=windows&style=flat-square" height="16" alt="Windows 10/11"></a> <a href="#download"><img src="https://img.shields.io/badge/Linux-AppImage%20%2B%20deb-FCC624?logo=linux&logoColor=black&style=flat-square" height="16" alt="Linux"></a> <a href="#faq"><img src="https://img.shields.io/badge/Gemini_Live-free_tier-4285F4?logo=googlegemini&logoColor=white&style=flat-square" height="16" alt="Gemini Live free tier"></a> <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green.svg?style=flat-square" height="16" alt="License: MIT"></a> <a href="https://github.com/krishbuilds01/skyglide"><img src="https://hits.sh/github.com/krishbuilds01/skyglide.svg?style=flat-square&label=visits&color=0a3fd6&labelColor=04165c" height="16" alt="Repo visits"></a> <a href="https://github.com/krishbuilds01/skyglide/releases"><img src="https://img.shields.io/github/downloads/krishbuilds01/skyglide/total?label=downloads&color=0a3fd6&labelColor=04165c&style=flat-square" height="16" alt="Downloads"></a>

> "Hey Skyglide, open YouTube and play some lofi."
> "Hey Skyglide, split Chrome into 4."
> "Hey Skyglide, show me where the export button is — don't click, teach me."

</div>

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


## Why Skyglide?

Skydive is locked behind ChatGPT Pro with limited hours. Skyglide is the
same idea — a voice agent that drives your real computer — **free**, on
more hardware, with more features.

- **Actually $0** — Gemini Live free tier, no card, no model bill
- **True hands-free** — "Hey Skyglide" wake word, mic off when disconnected
- **Every computer** — Mac Apple Silicon + Intel, Windows 64/32-bit, Linux
- **Canvas + guide mode** — writes on screen, teaches without clicking
- **Hard safety gate** — send/pay/delete waits for your Approve tap

## Features

- Voice + screen-text toggles, 6 voices with preview, cursor colours
- Click, type, scroll, drag, open apps, browser, tiling, volume, screenshot file
- Routines remembered by meaning, scheduled routines, history + undo
- Speed modes Balanced / Fast, Esc / Stop button / grab mouse to stop
- Local LLM typed mode (Ollama, offline) on Mac, Windows + Linux
- Optional local OmniParser grounding, local speech, MCP server

**Skydive wins the speed. Skyglide wins the features.** Skydive streams
live video, so it reacts faster. Skyglide does more, on more computers,
for $0: wake word, Intel Mac, 32-bit Windows, Linux, local LLM, tiling,
routines, and a hard approve gate.

## Download

[Latest release](https://github.com/krishbuilds01/skyglide/releases/latest)

| Your computer | File |
|---|---|
| Mac Apple Silicon | `Skyglide-<version>-macOS-Apple-Silicon.dmg` |
| Mac Intel | `Skyglide-<version>-macOS-Intel.dmg` |
| Windows 64-bit | `Skyglide-Windows-<version>-64bit.exe` |
| Windows 32-bit | `Skyglide-Windows-<version>-32bit.exe` |
| Linux | `Skyglide-Linux-<version>-x86_64.AppImage` / `-amd64.deb` |

**Mac:** drag to Applications, right-click → **Open** first time, grant
Mic + Accessibility + Screen Recording, paste free key.
**Windows:** portable EXE, SmartScreen → **More info → Run anyway**.
**Linux:** AppImage (`chmod +x`) or deb; needs `xdotool`/`wmctrl`, best
on X11 (Wayland native windows limited), no wake word yet.

**Free key (1 min):** [aistudio.google.com/apikey](https://aistudio.google.com/apikey)
— use a project with **no billing attached**. Key stays on your machine,
encrypted (Keychain / DPAPI / keyring).

**Local LLM:** panel Brain → Local LLM / Hybrid, Ollama at
`http://127.0.0.1:11434`, vision model like `qwen2.5vl`. Offline, no key,
slower than Gemini — honest trade.

## Say this

- "Hey Skyglide, open YouTube and play some lofi"
- "Split Chrome into 4"
- "Show me where Export is — don't click, teach me"
- "Every weekday at 9, run my morning routine"
- "Undo that" / "Stop"

## Privacy

No Skyglide server, no telemetry. When connected, voice + screenshots go
to Google with your key; free-tier content may improve Google products,
so keep passwords/banking off screen. Mic off disconnected unless wake
word on. Local LLM mode never leaves your machine.

## FAQ

**Really free?** Yes, free tier + no-billing project. Google limits apply.
**Mac/Windows warnings?** Not notarized/signed — Open Anyway / Run anyway.
**Offline?** Typed local-LLM mode yes; voice needs internet.
**OpenAI's Skydive?** No — independent, not affiliated with OpenAI/Google.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md)

## Credits & license

Forked from [Spacedive](https://github.com/abuzar0013/spacedive) by Abuzar
Akhtar (MIT, [LICENSE](LICENSE), [NOTICE](NOTICE)), then rebuilt and
extended. MIT licensed.

**⭐ Star the repo if Skyglide saves you $100/month.**

<sub>Free Skydive alternative · voice computer control · Mac, Windows, Linux · Gemini Live free tier · open source MIT</sub>
