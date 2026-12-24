# Best finds — Mac batch log

Sources checked 2026-12-25. Licence first, then what shipped.

## Smart Turn v3.2 endpointing — evaluated, optional, heuristic shipped

- Pipecat/Daily Smart Turn v3.2: **BSD-2-Clause**, 8M params
  (Whisper-Tiny encoder + pooling + MLP), last 8 s of 16 kHz mono in,
  turn-complete probability out, 23 languages.
  https://soniqo.audio/guides/turn ·
  https://huggingface.co/soniqo/Smart-Turn-v3.2-ONNX ·
  https://www.duplexcompute.com/research/silero-vad-smart-turn/
- Sizes: int8 ONNX ~8.7–11 MB, fp32 ~33 MB, CoreML export ~16.8 MB
  (~3.5 ms/window on Neural Engine per the CoreML export page).
  Skyglide's DMG is ~2.7 MB, so bundling would triple-to-sextuple
  the download for an endpointing nicety Gemini's own VAD already
  covers (200/250 ms silence). **Not bundled.**
- Shipped instead (`Finds.swift`): a transcript endpoint heuristic
  sets the mic-gate tail (finished 0.45 s / unsure 0.8 s / dangling
  "…and" 1.4 s, was flat 1.0 s), plus a fail-soft optional slot —
  drop a CoreML export at
  `~/Library/Application Support/Skyglide/smart-turn-v3.2.mlmodelc`
  (or `SKYGLIDE_SMART_TURN_MODEL`) and `SmartTurn.probability` runs
  it; absent/unloadable, the heuristic is the authority. Nothing is
  downloaded, ever. BSD-2-Clause would permit bundling later if the
  size trade ever flips; keep the copyright notice if it does.

## AX batched reads + Electron tree

- `AXUIElementCopyMultipleAttributeValues` (one round trip per
  element) and `AXManualAccessibility` were already shipped.
  https://usekeyway.com/blog/how-keyway-reads-mac-apps
- This batch adds `AXEnhancedUserInterface` (the Chromium variant)
  and a per-app 80 ms messaging timeout in `UIElements.enableTree`,
  used by both the tree walk and focus reads. Apple system API, no
  licence issue.

## Speculative prefetch + observation chunking + tiers

- Prefetch during speech already walked AX; now a browser-bound
  partial also warms the CDP socket (`Browser.warm`, throttled 5 s).
- Observation chunking: elements go to the model clickable-first
  under a 2600-char budget with the omitted count stated; the click
  cache keeps every element, so `click_named` still resolves labels
  the chunk dropped.
- Irreversibility tiers enforced in `Toolbox.run`, not just the
  prompt: reversible/speculative (instant path, scroll, open),
  confirm (Send/Pay/Delete/Place order clicks, trash, Enter in a
  messaging app, Cmd+Enter, scripted delete/send — needs an approved
  `confirm` within 3 min), never (shell script, erase, shutdown,
  keychain — refused outright).

## CDP compressed diffs

- `browser_read` on the same URL returns the clickable-label diff
  (+added / −gone) instead of every label again; new page or heavy
  churn returns the full read. `browser_open` still returns full.

## Programmatic before clicking

- Known System Settings panes open by `x-apple.systempreferences:`
  URL scheme from `open_app` ("wifi settings", "bluetooth", …) —
  no sidebar hunt.
- `apple_script` checks the target app actually publishes an `.sdef`
  before scripting it, and a script starting `//jxa` runs as JXA
  (`osascript -l JavaScript`) under the same app allowlist.

## Transition cache + six clocks

- App/window transitions are counted (cap 64 states); a next window
  seen twice is predicted and its cached controls survive the switch
  instead of being evicted and re-walked.
- `os_signpost` intervals for the six clocks — speech, partial,
  action, settle, observe, model — subsystem
  `com.krishbuilds01.skyglide`, category `clocks`. Zero cost when
  nobody records; `bench/finds-mac.js` holds the measured budget.

## Bench

`node bench/finds-mac.js` — pure-logic JS mirrors measured, sizes
counted; AX/CDP/model timings remain labelled estimates in
`bench/clocks.js` (no Mac in CI for this batch beyond build/test).
