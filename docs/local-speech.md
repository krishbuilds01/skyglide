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
| whisper.cpp `base.en` | 74M params | 148 MB | 277 MB | slower than tiny; see below |
| Piper `en_US-lessac-medium` | — | 61 MB | small | 3.3 s speech synthesised in ~1.8 s |

Round-trip check: Piper spoke a sentence, whisper `tiny.en` transcribed
it back word-perfect except the product name ("Skyglide" → "Cagillite").
`base.en` was measured too (277 MB peak RSS, exact on the 11 s JFK
sample like tiny) but it also misses the product name ("Kagolite") on
that synthetic voice, so base is not a magic fix for proper nouns —
commands are fine on tiny, and tiny is the faster default. Any modern
laptop runs both easily; even a 2 GB-free-RAM machine fits tiny.en +
Piper together.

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

Then wrap both CLIs in a small Python server. It must send CORS headers:
the panel is a `file://` page, so its POSTs preflight. Keep it bound to
`127.0.0.1` only.

```python
import base64, json, subprocess, tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class H(BaseHTTPRequestHandler):
    def _send(self, obj):
        body = json.dumps(obj).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers(); self.wfile.write(body)
    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        self.end_headers()
    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        with tempfile.TemporaryDirectory() as d:
            if self.path == '/transcribe':
                open(d + '/in.wav', 'wb').write(base64.b64decode(req['audio']))
                out = subprocess.run(['whisper-cli', '-m', 'ggml-base.en.bin',
                    '-f', d + '/in.wav', '-nt'], capture_output=True, text=True)
                self._send({'text': out.stdout.strip()})
            else:
                subprocess.run(['piper', '-m', 'en_US-lessac-medium.onnx',
                    '-f', d + '/out.wav'], input=req['text'].encode())
                self._send({'audio': base64.b64encode(
                    open(d + '/out.wav', 'rb').read()).decode()})
    def log_message(self, *a): pass

# Threaded: a slow transcribe must not queue a speak behind it.
ThreadingHTTPServer(('127.0.0.1', 8010), H).serve_forever()
```

## Status

Not wired into the Mac app yet — research notes only, nothing ships.
