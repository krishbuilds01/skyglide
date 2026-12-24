// Local wake-word prototype, fail-soft like the speech hook: Skyglide
// bundles no wake model. On Linux, if the user installs an external
// detector at ~/.local/bin/skyglide-wake (Vosk grammar keyword spotting
// needs no training and is Apache-2.0; openWakeWord code is Apache-2.0
// but its pretrained weights are CC-BY-NC-SA and "hey skyglide" would
// need a custom training run — docs/local-speech.md), main spawns it
// while wake is on and disconnected. Protocol: the detector prints a
// line "WAKE" per detection, nothing else. Absent/crashed detector =
// wake-unavailable, exactly today's behaviour. Mic stays off unless
// the user turned wake on.

// A detector line counts only if it is exactly WAKE (case/space tolerant),
// so detector chatter or a transcript can never wake the app by accident.
const isWakeLine = (line) => String(line ?? '').trim().toUpperCase() === 'WAKE';

// For transcript-based detectors (Vosk): the phrase, tolerating the ways
// small models hear it. "sky glide" split is the common one.
function isWakePhrase(text) {
  const t = String(text ?? '').toLowerCase().replace(/[^a-z ]+/g, ' ')
    .replace(/\s+/g, ' ').trim();
  return /(^| )hey (sky ?glide|sky ?glyde|skiglide)( |$)/.test(t);
}
module.exports = { isWakeLine, isWakePhrase };
