# Optional local speech (whisper.cpp + Piper)

Skyglide's voice normally runs on the free Gemini Live tier. For a fully
offline path — dictation into the command bar, spoken replies without a
network — you can run two small free models locally and expose them as
one tiny server. Nothing is bundled or downloaded by Skyglide itself,
same as the optional OmniParser icon server.

## Measured feasibility (dev VM, 4 CPU cores, under load)

| Piece | Model | Disk | Peak RAM | Speed |
|---|---|---|---|---|
| whisper.cpp `tiny.en` | 39M params | 75 MB | 170 MB | 11 s speech → text in ~2.2 s |
| whisper.cpp `base.en` | 74M params | 142 MB | ~390 MB | roughly 2× tiny's time, better names/accents |
| Piper `en_US-lessac-medium` | — | 61 MB | small | 3.3 s speech synthesised in ~1.8 s |

Round-trip check: Piper spoke a sentence, whisper `tiny.en` transcribed
it back word-perfect except the product name ("Skyglide" → "Cagillite").
That is tiny.en's honest limit: commands are fine, proper nouns and
accents want `base.en` or better. Any modern laptop runs both easily;
even a 2 GB-free-RAM machine fits tiny.en + Piper together.

Licences: whisper.cpp and Whisper weights are MIT. Piper's engine is
GPL-3.0 and each voice carries its own terms, so Piper must stay an
external process you install yourself — it is never bundled into this
MIT app.

## The hook

`shared/speech.js` speaks to `http://127.0.0.1:8010`:

```
POST /transcribe {"audio": "<base64 16 kHz wav>"} -> {"text": "..."}
POST /speak      {"text": "..."}                  -> {"audio": "<base64 wav>"}
```

No server running = silent fallback (60 s backoff), never an error.

## Run the server yourself

```sh
# Ears: build whisper.cpp once, grab a model
git clone --depth 1 https://github.com/ggml-org/whisper.cpp
cd whisper.cpp && sh ./models/download-ggml-model.sh base.en
cmake -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build -j

# Voice: Piper + one voice (check the voice's MODEL_CARD licence)
pip install piper-tts
# download en_US-lessac-medium.onnx (+ .onnx.json) from
# https://huggingface.co/rhasspy/piper-voices
```

Then wrap both CLIs in ~40 lines of Python (`http.server`): decode the
base64 wav to a temp file, run `whisper-cli -m models/ggml-base.en.bin
-f in.wav -nt`, return the text; for `/speak`, pipe the text to
`piper -m en_US-lessac-medium.onnx -f out.wav` and return it base64.
Keep it bound to `127.0.0.1` only.

## Status

Hook + contract + tests are in (`shared/speech.js`). Wiring it into the
panel (command-bar dictation, local spoken replies when Gemini is
unavailable) is the next loop — the models above are proven fast enough
that the wiring, not the inference, is the work.
