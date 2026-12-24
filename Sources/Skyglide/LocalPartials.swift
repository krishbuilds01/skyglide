import AVFoundation
import Speech
import os

/// Lane 0's local ear: on-device Speech partials during a call, racing the
/// server's inputTranscription so a clear command ("scroll down", "open
/// youtube") can fire before the round trip. Fail-soft by design: it only
/// runs when Speech was already authorized (for the wake word) and the
/// locale supports on-device recognition, it never asks permission, never
/// touches the mic engine (it reuses the same PCM chunks), and any error
/// disables it for the rest of the call — the server partials still drive
/// the same grammar. Audio never leaves the Mac through this path.
@MainActor
final class LocalPartials {
    /// Every partial guess for the current utterance, best first is not
    /// guaranteed; the grammar only fires on exact clear intents.
    var onPartial: ((String) -> Void)?

    private let recognizer: SFSpeechRecognizer? = {
        let locales = Locale.current.region?.identifier == "IN" ? ["en-IN", "en-US"] : ["en-US", "en-IN"]
        return locales.lazy.compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
            .first { $0.supportsOnDeviceRecognition }
    }()
    private var gate = MicGate()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var seconds = 0.0
    private var carry: UInt8?
    private var disabled = false
    /// Which utterance a callback belongs to: an old task answering
    /// late nilled the new attempt and could disable the ear.
    private var attemptID = 0
    private let log = Logger(subsystem: "com.krishbuilds01.skyglide", category: "local partials")
    private static let format = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                              sampleRate: 16000, channels: 1,
                                              interleaved: true)!

    /// Authorization checked once per call, not per mic chunk (20/s):
    /// it cannot change mid-call without the app being told, and
    /// stop() resets the cache for the next call.
    private var usableCache: Bool?
    private var usable: Bool {
        if let usableCache { return usableCache && !disabled }
        let value = recognizer != nil
            && SFSpeechRecognizer.authorizationStatus() == .authorized
        usableCache = value
        return value && !disabled
    }

    /// Feed every mic chunk; the gate keeps silence (and cost) out.
    func hear(_ chunk: Data, isSound: Bool) {
        guard usable else { return }
        switch gate.pass(chunk, isSound: isSound) {
        case .send(let chunks):
            if request == nil { begin() }
            for chunk in chunks { add(chunk) }
            // Long talk: restart with no overlap; intents already fired
            // stay fired (dedupe lives in Agent), a seam can only delay
            // the next command to the server partial.
            if seconds > 15 { restart() }
        case .endStream:
            finish()
        case .keepAlive, .nothing:
            break
        }
    }

    func stop() {
        attemptID += 1 // late callbacks are stale now
        task?.cancel()
        task = nil
        request = nil
        seconds = 0
        carry = nil
        gate = MicGate()
        disabled = false
        usableCache = nil
    }

    private func begin() {
        gate.tailSeconds = 1.0 // until this utterance's first partial
        guard let recognizer else { return }
        attemptID += 1
        let id = attemptID
        carry = nil // a held byte from the last utterance misaligns this one
        task?.cancel() // a finished task still owed an answer; new speech wins
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .search
        // Bias toward the grammar's vocabulary so partials land exact.
        request.contextualStrings = ["Hey \(WakeListener.name)", "open YouTube",
            "scroll down", "scroll up", "close tab", "new tab", "go back",
            "switch to", "search", "volume up", "volume down",
            "youtube kholo", "scroll neeche", "scroll upar", "peeche jao",
            "aawaz badhao", "tab band karo", "gaana chalao"]
        self.request = request
        seconds = 0
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            MainActor.assumeIsolated {
                guard let self, id == self.attemptID else { return }
                if let error {
                    // 1110: sound but no speech. Anything else: this ear
                    // is broken for the call; the server ear still works.
                    if (error as NSError).code != 1110 {
                        self.log.error("disabled: \(error.localizedDescription, privacy: .public)")
                        self.disabled = true
                    }
                    self.task = nil
                    self.request = nil
                    return
                }
                if let text, !text.isEmpty {
                    // Endpoint was computed nowhere: the gate held a
                    // flat 1.0 s tail after finished sentences and
                    // dangling ones alike. Finished flushes at 0.45 s,
                    // "open chrome and…" holds 1.4 s.
                    self.gate.tailSeconds = Endpoint.tail(for: text)
                    self.onPartial?(text)
                }
                if isFinal { self.task = nil; self.request = nil }
            }
        }
    }

    private func add(_ chunk: Data) {
        // PCM16 split across chunks (WakeWord already held the odd
        // byte; here it misaligned every later sample in the
        // utterance into noise the recognizer could not read).
        var chunk = chunk
        if let carry { chunk = Data([carry]) + chunk; self.carry = nil }
        if chunk.count % 2 == 1 {
            carry = chunk.last
            chunk = chunk.dropLast()
        }
        guard !chunk.isEmpty else { return }
        // A giant chunk allocated a giant recognizer buffer; the
        // last two seconds carry the command being spoken.
        if chunk.count > 64000 { chunk = Data(chunk.suffix(64000)) }
        seconds += Double(chunk.count) / 32000
        let frames = AVAudioFrameCount(chunk.count / 2)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: frames)
        else { return }
        buffer.frameLength = frames
        chunk.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: Int16.self).baseAddress
            else { return }
            buffer.int16ChannelData![0].update(from: base,
                                               count: Int(frames))
        }
        request?.append(buffer)
    }

    private func finish() {
        request?.endAudio()
        // Detach the ended request: the next utterance appended its
        // audio to it and the recognizer errored the ear off. The
        // task stays, so a late final can still fire what was said;
        // begin() bumps attemptID, so its callback then goes stale.
        request = nil
        carry = nil
        seconds = 0
    }

    private func restart() {
        task?.cancel()
        task = nil
        request = nil
        begin()
    }
}
