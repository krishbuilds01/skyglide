import AVFoundation

/// Mic in (16 kHz PCM16 mono) and Gemini's voice out (24 kHz PCM16 mono) on one engine,
/// so Apple's voice processing can cancel Skyglide's own voice out of the mic.
/// Call from the main thread; `onChunk` is delivered there too.
final class AudioIO {
    enum Purpose {
        /// Skyglide talks too, so its own voice has to be cancelled out of the mic.
        case call
        /// Only listening for the name. Nothing plays, and cancelling echo would take a fifth
        /// of a CPU core around the clock.
        case wakeWord
    }

    /// A PCM16 chunk, and what the local detector made of it.
    var onChunk: ((Data, SpeechDetector) -> Void)?

    var isPlaying: Bool { pendingBuffers > 0 || early.count - earlyHead > 0 }
    /// An engine is capturing right now (maybe the wake one, mid-handoff).
    var isListening: Bool { running != nil }
    /// Loudness of the last mic chunk, 0 to 1.
    var level: Float { speech.level.isFinite ? min(1, max(0, speech.level * 12)) : 0 }

    private static let voiceFormat = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    /// Starting an engine with echo cancelling takes up to 1.5 s, which would freeze the app.
    private static let queue = DispatchQueue(label: "com.krishbuilds01.skyglide.audio", qos: .userInitiated)

    private struct Running {
        let engine: AVAudioEngine
        /// Only for calls.
        let player: AVAudioPlayerNode?
        let echoCancelled: Bool
        /// Tells its chunks from those of an engine it replaced.
        let id: Int

        func stop() {
            engine.inputNode.removeTap(onBus: 0)
            player?.stop()
            engine.stop()
        }
    }

    private var running: Running?
    /// Counts starts and stops, so a start that was overtaken is thrown away.
    private var latest = 0
    /// Lock-guarded mirror of `latest` for the start queue: retries
    /// there launched the mic seconds after the user disconnected.
    private let latestLock = NSLock()
    private var latestMirror = 0
    private func bumpLatest() -> Int {
        latest += 1
        latestLock.lock(); latestMirror = latest; latestLock.unlock()
        return latest
    }
    private func isLatest(_ id: Int) -> Bool {
        latestLock.lock(); defer { latestLock.unlock() }
        return latestMirror == id
    }
    private var isStarting = false
    /// Arrived before the engine was up.
    private var early: [Data] = []
    private var earlyHead = 0
    private var earlyBytes = 0
    private var pendingBuffers = 0
    private var generation = 0
    private var configObserver: NSObjectProtocol?
    private var speech = SpeechDetector()
    /// Raw mic, before the echo guard zeroes it, for barge-in detection.
    private var rawSpeech = SpeechDetector()
    /// Last moments of muted mic, replayed when the user barges in so the
    /// first syllable that proved it was them is not lost.
    private var mutedRing: [Data] = []
    private var mutedHead = 0
    private var mutedBytes = 0
    /// Drops the second copy when the old and new engines overlap in a
    /// handoff, so the seam has neither a gap nor doubled audio.
    private var sequencer = ChunkSequencer()
    /// What the user last asked for; nil after stop(). Device-change
    /// restarts retry only while this still stands.
    private var wanted: Purpose?

    /// Returns at once. What ran before keeps listening until the new engine takes over, so
    /// nothing that is said in between gets lost.
    func start(for purpose: Purpose, failed: @escaping (Error) -> Void) {
        let id = bumpLatest()
        isStarting = true
        wanted = purpose
        let deliver = { [weak self] (pcm: Data, at: Double) in
            DispatchQueue.main.async { self?.deliver(pcm, from: id, at: at) }
        }
        Self.queue.async {
            // CoreAudio sometimes refuses the first start (-10875) right after
            // launch or a device change; a fresh engine a moment later works.
            let result = Result { () throws -> Running in
                var lastError: Error?
                // -10875 recurs after updates/device changes; keep retrying with
                // backoff instead of surfacing the error on first refusal.
                for attempt in 0..<8 {
                    // Overtaken or stopped: do not launch the mic at all.
                    guard self.isLatest(id) else {
                        throw NSError(domain: "Skyglide", code: 2,
                                      userInfo: [NSLocalizedDescriptionKey: "Start superseded"])
                    }
                    do { return try Self.launch(purpose, id: id, deliver: deliver) }
                    catch {
                        lastError = error
                        if attempt < 7 { Thread.sleep(forTimeInterval: min(0.4 * Double(attempt + 1), 2.0)) }
                    }
                }
                throw lastError!
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.latest == id else { return (try? result.get())?.stop() ?? () }
                self.isStarting = false
                switch result {
                case .success(let new): self.take(over: new, for: purpose)
                case .failure(let error):
                    // The engine that was already listening keeps listening:
                    // a failed upgrade must not deafen a working mic.
                    failed(error)
                }
            }
        }
    }

    private func take(over new: Running, for purpose: Purpose) {
        tearDown()
        running = new
        // Headphones plugged in, default device changed: the engine stops itself.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: new.engine, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard let self, let running = self.running, running.id == new.id, !self.isStarting, !running.engine.isRunning else { return }
                self.restart(for: purpose, attempts: 5)
            }
        }
        let waiting = earlyHead < early.count ? Array(early[earlyHead...]) : []
        early = []; earlyHead = 0; earlyBytes = 0
        waiting.forEach(play)
    }

    func stop() {
        _ = bumpLatest()
        isStarting = false
        wanted = nil
        early = []; earlyHead = 0; earlyBytes = 0
        mutedRing = []; mutedHead = 0
        mutedBytes = 0
        sequencer = ChunkSequencer()
        tearDown()
    }

    /// Device changed under us and the restart failed: keep trying while
    /// the user still wants this purpose, instead of going deaf for good.
    private func restart(for purpose: Purpose, attempts: Int) {
        start(for: purpose) { [weak self] _ in
            guard let self, attempts > 1, self.wanted == purpose else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                guard self.wanted == purpose, !self.isStarting,
                      self.running?.engine.isRunning != true else { return }
                self.restart(for: purpose, attempts: attempts - 1)
            }
        }
    }

    private func tearDown() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        generation += 1
        pendingBuffers = 0
        // Letting go of echo cancelling takes a third of a second, too long to wait for here.
        if let running { DispatchQueue.global(qos: .userInitiated).async { running.stop() } }
        running = nil
    }

    // MARK: Starting, off the main thread

    private static func launch(_ purpose: Purpose, id: Int, deliver: @escaping (Data, Double) -> Void) throws -> Running {
        guard purpose == .call else { return try launch(id: id, speaks: false, cancelsEcho: false, deliver: deliver) }
        // -10868 (format not supported) hits some devices with voice processing
        // or a fixed 48k mono mixer format. Try every combination, best first.
        var lastError: Error?
        // User turned echo cancelling off (it glitches on some outputs):
        // go straight to the plain engine, mic muted while speaking.
        let combos = Settings.echoCancellation
            ? [(true, true), (true, false), (false, false), (false, true)]
            : [(false, false), (false, true)]
        for (echo, fixed) in combos {
            do { return try launch(id: id, speaks: true, cancelsEcho: echo, fixedFormat: fixed, deliver: deliver) }
            catch { lastError = error }
        }
        throw lastError!
    }

    private static func launch(id: Int, speaks: Bool, cancelsEcho: Bool, fixedFormat: Bool = false, deliver: @escaping (Data, Double) -> Void) throws -> Running {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        if cancelsEcho {
            try input.setVoiceProcessingEnabled(true)
            input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        }
        let player = speaks ? AVAudioPlayerNode() : nil
        if let player {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: voiceFormat)
            // Set by hand because the default connection copies the device's format, which
            // doesn't work with the voice unit and is briefly invalid after it fails.
            engine.connect(engine.mainMixerNode, to: engine.outputNode,
                           format: fixedFormat ? AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1) : nil)
        }

        guard input.outputFormat(forBus: 0).sampleRate > 0 else {
            throw NSError(domain: "Skyglide", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone found"])
        }
        // No explicit format: right after a device change the reported one can be
        // stale, and AVAudioEngine crashes the app on a mismatch.
        let converter = MicConverter()
        // 2400 frames is ~50 ms at 48 kHz; 4800 added up to 100 ms of
        // chunk granularity to every word reaching Gemini.
        input.installTap(onBus: 0, bufferSize: 2400, format: nil) { buffer, when in
            if let pcm = converter.convert(buffer) { deliver(pcm, Self.seconds(when.hostTime)) }
        }

        let running = Running(engine: engine, player: player, echoCancelled: cancelsEcho, id: id)
        do {
            engine.prepare()
            try engine.start()
        } catch {
            running.stop()
            throw error
        }
        player?.play()
        return running
    }

    // MARK: Mic

    /// Asked once: the timebase never changes, and this ran per chunk.
    private static let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1e9
    }()

    private static func seconds(_ hostTime: UInt64) -> Double {
        guard hostTime > 0 else { return ProcessInfo.processInfo.systemUptime }
        return Double(hostTime) * timebase
    }

    private func deliver(_ pcm: Data, from id: Int, at start: Double) {
        // The running engine, or the one starting up beside it in a
        // handoff. Both may capture the same moment; the sequencer keeps
        // one copy, so switching engines neither gaps nor doubles.
        guard wanted != nil, id == running?.id || (isStarting && id == latest) else { return }
        let duration = Double(pcm.count / 2) / 16000
        guard sequencer.accept(start: start, duration: duration) else { return }
        rawSpeech.hear(pcm)
        switch EchoGuard.decide(echoCancelled: running?.echoCancelled ?? false,
                                isPlaying: isPlaying, level: rawSpeech.level,
                                isSpeech: rawSpeech.isSpeech) {
        case .pass:
            mutedRing = []; mutedHead = 0
            mutedBytes = 0
            speech.hear(pcm)
            onChunk?(pcm, speech)
        case .mute:
            // No echo cancelling and Skyglide is talking: hold the mic
            // back only until the user clearly speaks over it.
            mutedRing.append(pcm)
            mutedBytes += pcm.count
            // Head index, not removeFirst: shifting the ring on every
            // muted chunk while Skyglide talks (bench/cont8-mac.js).
            while mutedBytes > 19200, mutedRing.count - mutedHead > 1 {
                mutedBytes -= mutedRing[mutedHead].count
                mutedHead += 1
            }
            if mutedHead > 64 { mutedRing.removeFirst(mutedHead); mutedHead = 0 }
            let silence = Data(count: pcm.count)
            speech.hear(silence)
            onChunk?(silence, speech)
        case .bargeIn:
            // The user, over Skyglide's own voice. Cut the reply and send
            // the held-back onset with this chunk, so nothing they said
            // while proving it was them is lost.
            var onset = Data()
            onset.reserveCapacity(mutedBytes + pcm.count)
            if mutedHead < mutedRing.count {
                for chunk in mutedRing[mutedHead...] { onset.append(chunk) }
            }
            onset.append(pcm)
            mutedRing = []; mutedHead = 0
            mutedBytes = 0
            stopPlayback()
            speech.hear(onset)
            onChunk?(onset, speech)
        }
    }

    // MARK: Playback

    func play(_ pcm: Data) {
        guard let player = running?.player, running?.engine.isRunning == true else {
            // Bounded by bytes, not just count: 200 giant chunks
            // buffered a whole reply (and more) during a stuck start.
            if isStarting {
                early.append(pcm); earlyBytes += pcm.count
                // Head index, not removeFirst shifting per chunk.
                while earlyBytes > 48000 * 30, early.count - earlyHead > 1 {
                    earlyBytes -= early[earlyHead].count
                    earlyHead += 1
                }
                if earlyHead > 128 { early.removeFirst(earlyHead); earlyHead = 0 }
            }
            return
        }
        let count = pcm.count / 2
        // A malformed giant chunk must not allocate unbounded buffers.
        guard count > 0, count <= 24000 * 60,
              let buffer = AVAudioPCMBuffer(pcmFormat: Self.voiceFormat, frameCapacity: AVAudioFrameCount(count)) else { return }
        buffer.frameLength = AVAudioFrameCount(count)
        let out = buffer.floatChannelData![0]
        pcm.withUnsafeBytes { raw in
            // Bound pointer, not loadUnaligned per sample. PCM16 from
            // Gemini is little-endian like every Mac.
            let samples = raw.bindMemory(to: Int16.self)
            for i in 0..<count { out[i] = Float(samples[i]) / 32768 }
        }
        pendingBuffers += 1
        let current = generation
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                self.pendingBuffers -= 1
            }
        }
    }

    func stopPlayback() {
        generation += 1
        pendingBuffers = 0
        early = []; earlyHead = 0; earlyBytes = 0
        running?.player?.stop()
        if running?.engine.isRunning == true { running?.player?.play() }
    }
}

/// Turns whatever the mic delivers into 16 kHz PCM16 mono. Used on the tap's thread only.
private final class MicConverter: @unchecked Sendable {
    private static let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    private var converter: AVAudioConverter?

    func convert(_ buffer: AVAudioPCMBuffer) -> Data? {
        let rate = buffer.format.sampleRate
        // A bogus rate (1 Hz, 1e9) made the capacity below overflow
        // AVAudioFrameCount and trap on the tap thread.
        guard rate.isFinite, rate >= 8000, rate <= 192000,
              buffer.format.channelCount > 0,
              buffer.format.channelCount <= 32,
              buffer.frameLength <= 48000 * 4 else { return nil }
        if converter?.inputFormat.sampleRate != rate {
            converter = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)
                .flatMap { AVAudioConverter(from: $0, to: Self.output) }
        }
        guard let converter, let source = buffer.floatChannelData, buffer.frameLength > 0,
              let mono = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: buffer.frameLength) else { return nil }
        // Voice processing can hand over many channels; only the first is the clean mic.
        mono.frameLength = buffer.frameLength
        let stride = buffer.stride
        if stride == 1 {
            mono.floatChannelData![0].update(from: source[0], count: Int(buffer.frameLength))
        } else {
            for i in 0..<Int(buffer.frameLength) { mono.floatChannelData![0][i] = source[0][i * stride] }
        }

        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * Self.output.sampleRate / rate) + 32
        guard let result = AVAudioPCMBuffer(pcmFormat: Self.output, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: result, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return mono
        }
        guard error == nil, result.frameLength > 0 else { return nil }
        return Data(bytes: result.int16ChannelData![0], count: Int(result.frameLength) * 2)
    }
}

/// Rough local sound detector, for any chunk length. Gemini does the real turn detection;
/// this only decides what is worth sending at all.
struct SpeechDetector {
    private(set) var level: Float = 0
    private var floor: Float = 0.005
    private var loudTime: Double = 0

    /// Anything above the room's background, so quiet speech passes too.
    private(set) var isSound = false
    /// Clearly someone talking, for at least a moment.
    private(set) var isSpeech = false

    mutating func hear(_ pcm: Data) {
        let count = pcm.count / 2
        guard count > 0 else { return }
        // Integer sum of squares, one divide+sqrt at the end: a Float
        // divide per sample ran on every 50 ms chunk (bench/cont11-mac.js).
        var sum: Int64 = 0
        // Stride-sample giant chunks: summing every sample of a
        // multi-megabyte barge-in onset (or a malformed chunk)
        // overflowed Int64 and stalled the mic path. RMS over a
        // strided subset is the same detector decision.
        let step = max(1, count / 16000)
        var sampled = 0
        pcm.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            var i = 0
            while i < count {
                let value = Int64(samples[i])
                sum += value * value
                sampled += 1
                i += step
            }
        }
        let countForLevel = max(1, sampled)
        let duration = Double(count) / 16000
        level = Float((Double(sum) / Double(countForLevel)).squareRoot() / 32768)
        isSound = level > max(0.0025, floor * 2)
        // Hangover, not reset: one quiet chunk between syllables used to
        // zero loudTime, so barge-in/pre-move needed 150 ms all over again.
        loudTime = level > max(0.008, floor * 3)
            ? loudTime + duration : max(0, loudTime - duration * 2)
        isSpeech = loudTime >= 0.15
        // Follow quiet at once and noise slowly, so steady noise stops
        // counting. Floored: digital silence collapsed it to 0, after
        // which any hiss counted as sound.
        floor = max(0.001, level < floor ? level
            : floor + (level - floor) * Float(min(1, duration * 0.1)))
    }
}

/// Lets sound through and keeps silence on this Mac. Local ears only
/// (wake word, on-device partials): the call itself streams continuously
/// while connected, so no gate tail can cut the user off mid-thought or
/// swallow speech too quiet for the local detector.
struct MicGate {
    enum Action: Equatable { case send([Data]), endStream, keepAlive, nothing }

    /// Sent ahead of the first sound, so words don't lose their beginning.
    private static let leadIn = 0.5
    /// Well past the server's own end-of-turn silence, which needs to hear the pause.
    /// Adaptive (Endpoint): finished sentences flush at 0.45 s, dangling
    /// ones hold 1.4 s; flat 1.0 s was both slow and occasionally early.
    var tailSeconds = 1.0
    /// The server hangs up after 120 seconds without a message.
    private static let keepAliveEvery = 60.0

    private var waiting: [Data] = []
    private var waitingHead = 0
    private var waitingTime = 0.0
    private var quietTime = 0.0
    private(set) var isOpen = false

    mutating func pass(_ chunk: Data, isSound: Bool) -> Action {
        // Empty chunks never aged the lead-in ring: it grew forever.
        guard chunk.count >= 2 else { return .nothing }
        // One giant chunk was kept whole as lead-in and sent whole;
        // the last second is all the gate ever replays.
        let chunk = chunk.count > 32000
            ? Data(chunk.suffix(32000)) : chunk
        let duration = Double(chunk.count / 2) / 16000
        quietTime = isSound ? 0 : quietTime + duration
        if isOpen {
            // NaN tail never ended the stream; negative ended it at once.
            let tail = tailSeconds.isFinite ? min(max(tailSeconds, 0.1), 5) : 1.0
            guard quietTime >= tail else { return .send([chunk]) }
            isOpen = false
            quietTime = 0
            return .endStream
        }
        waiting.append(chunk)
        waitingTime += duration
        // Head index, not removeFirst: shifting the lead-in ring on
        // every silent chunk is O(n) work for O(1) bookkeeping.
        while waitingTime > Self.leadIn, waiting.count - waitingHead > 1 {
            waitingTime -= Double(waiting[waitingHead].count / 2) / 16000
            waitingHead += 1
        }
        if waitingHead > 64 {
            waiting.removeFirst(waitingHead)
            waitingHead = 0
        }
        if isSound {
            let lead = Array(waiting[waitingHead...])
            waiting = []; waitingHead = 0; waitingTime = 0
            isOpen = true
            return .send(lead)
        }
        if quietTime >= Self.keepAliveEvery {
            quietTime = 0
            return .keepAlive
        }
        return .nothing
    }
}

/// One copy of each moment of mic audio, whichever engine captured it.
/// During a wake-to-call handoff both engines run at once; chunks whose
/// capture window is already covered are the second copy and drop.
struct ChunkSequencer {
    private var coveredUntil = -Double.infinity

    mutating func accept(start: Double, duration: Double) -> Bool {
        guard start.isFinite, duration.isFinite, duration > 0 else { return false }
        // Host clock reset (sleep/device change): every later chunk sat
        // behind coveredUntil and dropped, deaf until the clock caught up.
        if start + duration < coveredUntil - 1 { coveredUntil = -Double.infinity }
        // A chunk starting inside covered audio is overlap, unless it
        // reaches well past it (then it is mostly new speech).
        guard start + duration > coveredUntil + 0.02 else { return false }
        // A malformed giant duration covered the next hour: every
        // real chunk dropped as a duplicate, deaf until it passed.
        coveredUntil = max(coveredUntil, start + min(duration, 2))
        return true
    }
}

/// What to do with a mic chunk while Skyglide itself is talking.
/// Echo cancelling on: always pass, the user can barge in any time.
/// Off: mute only while the reply plays, and only until the user is
/// clearly speaking over it — then barge in, never stay deaf.
enum EchoGuard {
    enum Decision: Equatable { case pass, mute, bargeIn }

    /// Clearly a person at the mic, not the speakers across the room.
    static let bargeLevel: Float = 0.018

    static func decide(echoCancelled: Bool, isPlaying: Bool, level: Float, isSpeech: Bool) -> Decision {
        guard !echoCancelled, isPlaying else { return .pass }
        return isSpeech && level > bargeLevel ? .bargeIn : .mute
    }
}

/// Mic audio held while the connection is down or still coming up, so a
/// reconnect never eats what the user said during it. Bounded: the
/// oldest audio drops first, speech from half a minute ago helps nobody.
struct AudioQueue {
    static let capacitySeconds = 30.0
    private var chunks: [Data] = []
    private var head = 0
    private(set) var seconds = 0.0
    var isEmpty: Bool { chunks.count - head == 0 }

    mutating func push(_ chunk: Data) {
        guard chunk.count >= 2 else { return }
        // One giant chunk was kept whole past the 30 s cap. Odd
        // trailing byte dropped: it misaligned every later sample.
        let cap = Int(Self.capacitySeconds * 32000)
        var chunk = chunk.count > cap ? Data(chunk.suffix(cap - cap % 2)) : chunk
        if chunk.count % 2 == 1 { chunk = chunk.dropLast() }
        chunks.append(chunk)
        seconds += Double(chunk.count) / 32000
        // Head index at the 30 s cap (600 chunks): removeFirst shifted
        // the whole queue on every chunk of a long reconnect.
        while seconds > Self.capacitySeconds, chunks.count - head > 1 {
            seconds -= Double(chunks[head].count) / 32000
            head += 1
        }
        if head > 128 {
            chunks.removeFirst(head)
            head = 0
        }
    }

    mutating func drain() -> [Data] {
        defer { chunks = []; head = 0; seconds = 0 }
        return head < chunks.count ? Array(chunks[head...]) : []
    }

    mutating func clear() { chunks = []; head = 0; seconds = 0 }
}
