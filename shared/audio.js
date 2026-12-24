// Mic samples -> the 16 kHz Gemini Live and the local speech server expect.
// AudioContext({sampleRate:16000}) is a request, not a promise: some
// machines hand back 44100/48000, and labelling that 16000 makes speech
// slow-motion gibberish the model cannot understand. Downsampling
// box-averages each output's input window: plain linear picks every
// 3rd sample at 48k->16k, aliasing hiss/fan noise above 8 kHz down
// into the speech band the model listens to. Pure so tests can pin it.
function resample(samples, fromRate, toRate) {
  if (!samples || !samples.length) return new Float32Array(0);
  if (!(fromRate > 0) || !(toRate > 0) || fromRate === toRate)
    return samples instanceof Float32Array ? samples : Float32Array.from(samples);
  const n = Math.max(1, Math.round(samples.length * toRate / fromRate));
  const out = new Float32Array(n);
  if (fromRate > toRate) {
    const ratio = fromRate / toRate;
    for (let i = 0; i < n; i++) {
      const a = Math.floor(i * ratio), b = Math.min(samples.length,
        Math.max(a + 1, Math.floor((i + 1) * ratio)));
      let sum = 0;
      for (let j = a; j < b; j++) sum += samples[j];
      out[i] = sum / (b - a);
    }
    return out;
  }
  const step = (samples.length - 1) / Math.max(1, n - 1);
  for (let i = 0; i < n; i++) {
    const pos = i * step, lo = Math.floor(pos), hi = Math.min(samples.length - 1, lo + 1);
    out[i] = samples[lo] + (samples[hi] - samples[lo]) * (pos - lo);
  }
  return out;
}
module.exports = { resample };
