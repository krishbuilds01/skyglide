# Crazy tools evaluation (Mac, 2026-12-25)

Seven candidates checked against licence, size and what Skyglide already
has. Rule applied: no heavy bundled model or download without a licence
and size check; anything optional must fail soft. Versions pinned as
found on the day; re-check before adopting a deferred one.

## Integrated now

### VoiceProcessingIO AEC toggle — Apple, built in, 0 bytes
`AVAudioEngine.inputNode.setVoiceProcessingEnabled(true)` (macOS 10.15+)
gives echo cancelling + noise suppression + gain; Skyglide already ran
it for calls. What was missing was an escape hatch: voice processing
builds an aggregate device and breaks on some Spatial Audio, Bluetooth
and aggregate outputs. Now a Panel toggle ("Echo cancelling", default
on); off goes straight to the plain engine and the mic mutes while
Skyglide speaks, the existing fail-soft path. Applies from next connect
(the unit cannot toggle while the engine runs).
Sources: https://mediacoding.dev/library/use-voice-processing-for-echo-cancellation
https://www.forasoft.com/ship-log/spatial-audio-vpio

### Set-of-Mark numbered grounding — technique, no dependency
Yang et al., "Set-of-Mark Prompting Unleashes Extraordinary Visual
Grounding in GPT-4V", arXiv:2310.11441 (2023); reference code MIT.
Skyglide's marks come from the Accessibility tree instead of a
segmentation model: when a screenshot goes out, up to 40 clickable
controls get numbered badges drawn on the picture, the elements list
carries matching `[n]` prefixes, and the new `click_mark` tool clicks
the exact centre. Marks die with the screen they were drawn on (same
app, same window, 60 s). Drawing failure returns the plain frame.
Source: https://arxiv.org/abs/2310.11441

### AX snapshot diffs — idea from AXorcist, own code
AXorcist (openclaw/AXorcist, MIT, macOS 14+) is a chainable Swift
Accessibility wrapper. Not adopted as a dependency: it declares Swift
6.2 tools and its CI needs an Xcode 27 SDK, while Skyglide builds with
swift-tools 5.9 and already has its own AX walker with exact centres
and state signatures. The borrowed idea is snapshot comparison: every
observe now diffs the element list against the previous snapshot of
the same window and reports `changed` lines (appeared / vanished /
moved / state changed, capped at 12) so the model sees what its last
action did without re-reading the whole list.
Source: https://github.com/openclaw/AXorcist

### Ghost OS recipes — MIT idea, own code
Ghost OS (ghostwright/ghost-os, MIT, v2.2.1) saves parameterized JSON
recipes (`{{recipient}}`) replayed in seconds. Skyglide routines were
plain text; they now support the same placeholder shape:
`save_routine` steps may hold `{{param}}`, `get_routine` takes
`params: "name=value, name2=value2"` and fills them. Unfilled
placeholders stay visible and are named with "ask the user, do not
guess" — never silently dropped. No Ghost OS code or recipes copied.
Source: https://github.com/ghostwright/ghost-os

### OSWorld-style bench — Apache-2.0 shape, own tasks
OSWorld (xlang-ai/OSWorld, Apache-2.0) scores agents on 369 real-OS
tasks with execution-based checks, but targets an Ubuntu VM.
`bench/mac-tasks.js` borrows the shape for the Mac: 12 tasks with a
spoken instruction, step budget, confirm flag where state changes, and
a check verifiable from machine state (file exists, `pbpaste`, defaults)
— never from the agent's claim. The script validates the suite and
times mark selection + snapshot diff; running the tasks needs a real
Mac with Skyglide connected.
Source: https://systems-analysis.info/eng/OSWorld

## Deferred, with the hook noted

### FluidAudio: Silero VAD + Parakeet partials + Kokoro acks
FluidInference/FluidAudio, Apache-2.0 SDK, latest v0.18.8
(2026-12-20), Swift 6.0+, models downloaded from Hugging Face on first
use (Parakeet TDT 0.6B batch / Parakeet EOU 120M streaming, Silero VAD,
Kokoro 82M TTS; Kokoro ANE v3 needs macOS 15, Skyglide targets 14).
Models are MIT/Apache-2.0 per the project, but each model's own licence
must be re-checked before redistribution, and the downloads are
hundreds of MB — against "completely free, light" and the current
design where Apple's on-device Speech already provides wake word and
local partials with no download, and Gemini provides the voice.
Hook if adopted later: replace `LocalPartials`' recognizer behind its
existing fail-soft interface (Silero VAD gating + Parakeet EOU
partials), Kokoro only for short local acks, all opt-in with the
download size shown before fetching. Pin exactly, e.g.
`.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8")`,
and re-verify model licences/sizes at that version first.
Source: https://github.com/FluidInference/FluidAudio

### sherpa-onnx wake word
k2-fsa sherpa-onnx, Apache-2.0; English keyword-spotting model
`sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01`, Apache-2.0,
int8 files about 5 MB total (encoder 4.6 MB, decoder 1.1 MB, joiner
160 KB). The model is small; the runtime is a C++ xcframework that
would grow the app and add a second speech stack. Today's wake word
uses Apple's on-device recognition: free, no download, already
permission-gated and opt-in. Deferred until wake accuracy on real
Macs proves to be the bottleneck; if adopted, bundle only the int8
model above, pin the runtime version, and keep Apple Speech as the
fail-soft fallback.
Source: https://shankr.dev/blog/kws-commandcapture/
