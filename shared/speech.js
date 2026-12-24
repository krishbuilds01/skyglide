// Optional local speech server hook, same pattern as OmniParser icons:
// Skyglide bundles no speech models; if the user runs a small local server
// (whisper.cpp for ears, Piper for voice — docs/local-speech.md), this
// talks to it. Absent server = silent null, 60 s backoff, never an error
// in the user's face. Measured in the dev VM (4 CPU, loaded):
// whisper.cpp tiny.en 75 MB model, 170 MB peak RSS, 11 s of speech
// transcribed in ~2.2 s; Piper medium voice 61 MB, 3.3 s of speech
// synthesised in ~1.8 s. Both free; Piper's engine is GPL so it stays an
// external process, never bundled into this MIT app.
//
// Server contract (http://127.0.0.1:8010):
//   POST /transcribe {"audio": "<base64 16 kHz wav>"} -> {"text": "..."}
//   POST /speak      {"text": "..."}                  -> {"audio": "<base64 wav>"}
function createSpeech(opts = {}) {
  const base = opts.base || 'http://127.0.0.1:8010';
  const fetchImpl = opts.fetch || fetch;
  const failedAt = {}; // per path: dead /speak must not block /transcribe
  async function post(path, body, timeoutMs) {
    if (Date.now() - (failedAt[path] || 0) < 60000) return null;
    try {
      const r = await fetchImpl(base + path, {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body), signal: AbortSignal.timeout(timeoutMs),
      });
      if (!r.ok) throw new Error('speech server ' + r.status);
      return await r.json();
    } catch { failedAt[path] = Date.now(); return null; }
  }
  return {
    // -> transcript string, or null when no local server is running.
    async transcribe(wavBase64) {
      if (!wavBase64) return null;
      const j = await post('/transcribe', { audio: wavBase64 }, 30000);
      return typeof j?.text === 'string' ? j.text.trim() : null;
    },
    // -> base64 wav, or null when no local server is running.
    async speak(text) {
      if (!String(text || '').trim()) return null;
      const j = await post('/speak', { text: String(text) }, 30000);
      return typeof j?.audio === 'string' && j.audio ? j.audio : null;
    },
  };
}
// Float32 mic samples -> 16-bit PCM wav bytes (what /transcribe expects).
// Pure so tests can pin the header; the panel base64s the result.
function encodeWav(samples, sampleRate = 16000) {
  if (!(sampleRate > 0)) sampleRate = 16000; // 0/NaN wrote a junk header
  const n = samples.length, out = new Uint8Array(44 + n * 2), v = new DataView(out.buffer);
  const str = (off, s) => { for (let i = 0; i < s.length; i++) out[off + i] = s.charCodeAt(i); };
  str(0, 'RIFF'); v.setUint32(4, 36 + n * 2, true); str(8, 'WAVEfmt ');
  v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
  v.setUint32(24, sampleRate, true); v.setUint32(28, sampleRate * 2, true);
  v.setUint16(32, 2, true); v.setUint16(34, 16, true); str(36, 'data');
  v.setUint32(40, n * 2, true);
  for (let i = 0; i < n; i++)
    v.setInt16(44 + i * 2, Math.max(-1, Math.min(1, samples[i] || 0)) * 32767, true);
  return out;
}
module.exports = { createSpeech, encodeWav };
