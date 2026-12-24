import AppKit
import AVFoundation
import Combine
import os

/// Ties the pieces together: mic and screen to Gemini, Gemini's voice and tool calls to the Mac.
@MainActor
final class Agent: ObservableObject {
    enum Phase: Equatable {
        /// Not set up yet.
        case off
        /// Hung up. The wake word or the Connect button starts the next call.
        case disconnected
        case connecting, ready
        case failed(String)
    }

    @Published private(set) var phase: Phase = .off { didSet { updateMood() } }
    /// Mic off and replies as text, for typing instead of talking.
    @Published private(set) var quiet = false
    /// A typed task is running on the local LLM.
    @Published private(set) var localBusy = false
    private var localTask: Task<Void, Never>?
    private var localQueue: [String] = []
    /// Estimated free quota left today, 0...1, for the panel bar.
    @Published private(set) var quotaLeft = Settings.quotaLeft
    private var sessionTokens = 0
    var isOnCall: Bool { phase == .ready || phase == .connecting }
    /// No call, but set up for one: hung up, or the last one failed.
    private var isWaiting: Bool { if case .failed = phase { return true } else { return phase == .disconnected } }
    /// The latest exchange.
    private var heardText = ""
    private var saidText = ""
    private var saidAt = Date.distantPast
    /// Gemini refused the key; the argument says why.
    var onKeyRejected: ((String) -> Void)?
    /// Called right before tools run.
    var onTask: (() -> Void)?

    private let log = Logger(subsystem: "com.krishbuilds01.skyglide", category: "agent")
    private let overlay = Overlay()
    private let audio = AudioIO()
    private let wake = WakeListener()
    private let localPartials = LocalPartials()
    private lazy var toolbox = Toolbox(overlay: overlay)

    private var client: LiveClient?
    private var resumeHandle: String?
    /// The last few exchanges, for connections that can't be resumed. Kept in memory only.
    private var history: [Exchange] = []
    private var startedFresh = true
    private var failedAttempts = 0
    private var reconnectTask: Task<Void, Never>?
    private var reconnectWhenIdle = false
    private var activity: NSObjectProtocol?
    private var hangUpAfterReply = false
    private var introduceVoice = false
    private var voiceIsNew = false
    /// What the current connection answers with.
    private var output = OutputModality.audio
    /// Set once Gemini turns TEXT down, so it is asked only once per launch.
    private var textRefused = false

    private var queue: [[ToolCall]] = []
    /// Model clock: response sent -> next tool calls arrive.
    private var modelClock: OSSignpostIntervalState?
    /// Fast-path fires (key -> when), for deduping the model's repeat.
    private var instantFired: [String: Date] = [:]
    /// Search fire times for the growing-query cap: counting them
    /// filtered the whole fired map per search intent per partial.
    private var searchFiredAt: [Date] = []
    private var instantCount = 0
    private var running: [ToolCall] = []
    private var worker: Task<Void, Never>?
    private var cancelledCalls: Set<String> = []
    /// From the first tool call to the end of the model's turn, thinking in between included.
    private var taskRunning = false
    /// The task has used the mouse or keyboard, not just looked or pointed.
    private var usedHands = false
    private var halt = Halt()
    private var takeover = Takeover()

    /// Mic audio waiting for the connection: connecting, or reconnecting
    /// after a drop. The mic never stops for the network; what the user
    /// says during a reconnect is sent, in order, when it lands.
    private var micQueue = AudioQueue()
    /// What was said with the wake phrase, sent ahead of live audio.
    private var wakeAudio: [Data] = []
    private var capturing = false
    /// First frame, captured while the setup handshake runs so ready
    /// does not pay capture serially before the model can see.
    private var prewarmFrame: (frame: Frame, at: Date)?
    private var connectGeneration = 0
    /// The last picture sent on the video stream of this connection.
    private var sentFingerprint: [UInt8] = []
    private var lastFrameAt = Date.distantPast
    private var lastSpeechAt = Date.distantPast
    private var lastMoodAt = Date.distantPast

    private var escapeMonitors: [Any] = []
    private var escapeKey = EscapeKey()
    private var mouseMonitor: Any?
    /// Stands in for the mic's clock while it is off.
    private var quietTimer: Timer?
    /// This call was started by saying the name.
    private var wasCalled = false
    /// Typed while the connection wasn't up yet.
    private var typedText: String?

    /// Last partial fast-pathed: local Speech and the server race the
    /// same words in, and the loser used to re-parse + re-resolve.
    private var lastPartial: (text: String, at: Date)?
    private var heardIsOld = true
    private var saidIsOld = true
    private var announceReady = false

    init() {
        audio.onChunk = { [weak self] pcm, detector in
            MainActor.assumeIsolated { self?.heard(pcm, detector) }
        }
        wake.onWake = { [weak self] audio in self?.answer(audio) }
        // Lane 0: on-device partials race the server transcription into
        // the same grammar; dedupe makes the loser harmless.
        localPartials.onPartial = { [weak self] text in self?.fastPath(text) }
        overlay.onStop = { [weak self] in self?.hangUp() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isWaiting { return self.waitForWakeWord() }
                guard self.phase == .ready || self.phase == .connecting else { return }
                if !self.quiet { self.startMic() }
                self.connect()
            }
        }
    }

    // MARK: Lifecycle

    /// Starts a call. `announce` says so under the cursor once it is up, for the first run.
    func start(announce: Bool = false) {
        guard Settings.apiKey != nil else { return }
        stop()
        announceReady = announce
        watchUser()
        startMic()
        stayAwake()
        failedAttempts = 0
        connect()
    }

    private func startMic(retries: Int = 10) {
        // After an update macOS can drop the mic grant; ask again instead of
        // starting the engine into a -10875 refusal loop.
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            audio.start(for: .call) { [weak self] error in
                guard let self else { return }
                // The wake engine is still capturing: stay on it (mic
                // streaming, just no echo cancelling or voice out yet)
                // and keep retrying the call engine instead of hanging up.
                if retries > 0, self.audio.isListening, self.isOnCall, !self.quiet {
                    self.log.error("call mic failed, still listening: \(error.localizedDescription, privacy: .public)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        guard let self, self.isOnCall, !self.quiet else { return }
                        self.startMic(retries: retries - 1)
                    }
                } else {
                    self.fail("Microphone problem — check System Settings → Privacy → Microphone, then reconnect. (\(error.localizedDescription))")
                }
            }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.startMic() }
                    else { self?.fail("Microphone permission denied — enable Skyglide in System Settings → Privacy → Microphone.") }
                }
            }
        default:
            fail("Microphone permission denied — enable Skyglide in System Settings → Privacy → Microphone.")
        }
    }

    /// Everything off, the mic included.
    func stop() {
        localQueue = []
        localTask?.cancel()
        localTask = nil
        localBusy = false
        reconnectTask?.cancel()
        dropConnection()
        audio.stop()
        endQuiet()
        typedText = nil
        overlay.hide()
        wake.reset()
        localPartials.stop()
        micQueue.clear()
        wakeAudio = []
        wasCalled = false
        introduceVoice = false
        // The next call is a new conversation. What was open or said in this one may no longer hold.
        resumeHandle = nil
        history = []
        (heardText, saidText) = ("", "")
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        phase = .off
    }

    /// Keeps macOS from napping a windowless app while it listens.
    private func stayAwake() {
        guard activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Listening")
    }

    // MARK: Hanging up and waking

    /// Ends the call but keeps the app around. The mic goes off with it, unless the user
    /// turned on the wake word.
    func hangUp() {
        log.info("hung up")
        let audible = speaks
        stop()
        phase = .disconnected
        if audible { NSSound(named: "Bottle")?.play() }
        waitForWakeWord()
    }

    func wakeWordChanged() {
        if isWaiting {
            waitForWakeWord()
        } else if Settings.wakeWord, !wake.isUsable, !WakeListener.isDenied {
            WakeListener.askPermission {}
        }
    }

    private func waitForWakeWord() {
        wake.reset()
        guard Settings.wakeWord else { return audio.stop() }
        guard wake.isUsable else {
            audio.stop()
            if !WakeListener.isDenied {
                WakeListener.askPermission { [weak self] in
                    guard let self, self.isWaiting, self.wake.isUsable else { return }
                    self.waitForWakeWord()
                }
            }
            return
        }
        stayAwake()
        audio.start(for: .wakeWord) { [weak self] error in
            self?.log.error("wake word mic: \(error.localizedDescription, privacy: .public)")
            // Most likely another app or a device change got in the way.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                guard let self, self.isWaiting else { return }
                self.waitForWakeWord()
            }
        }
    }

    /// The user said the name. The mic keeps running, and what they said goes out first.
    private func answer(_ spoken: [Data]) {
        guard isWaiting else { return }
        log.info("woken up")
        // Sent first on connect; live mic audio queues behind it, and the
        // continuous stream carries the pause after it, so the server
        // hears the end of the sentence without a synthetic one. The wake
        // engine keeps capturing until the call engine takes over, and
        // AudioIO drops the overlap copy: no gap, no double.
        wakeAudio = spoken
        wasCalled = true
        if Settings.voiceOutput { NSSound(named: "Pop")?.play() }
        watchUser()
        // The one that heard the name listens on until this one is ready.
        startMic()
        failedAttempts = 0
        connect()
    }

    /// Esc or reaching for the mouse stops whatever is running, except when Skyglide did it
    /// itself. Installed on start: a monitor added before Accessibility is granted stays deaf.
    private func watchUser() {
        if mouseMonitor == nil {
            mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != Computer.eventTag else { return }
                MainActor.assumeIsolated { self?.userUsedMouse(event) }
            }
        }
        // Re-armed on every start: a monitor added before Accessibility was
        // granted stays deaf, and a global monitor never sees keys while
        // Skyglide's own panel or type box is key — so watch both ways.
        escapeMonitors.forEach(NSEvent.removeMonitor)
        escapeMonitors = []
        let pressed: (NSEvent) -> Void = { [weak self] event in
            guard event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
                  event.cgEvent?.getIntegerValueField(.eventSourceUserData) != Computer.eventTag else { return }
            MainActor.assumeIsolated { self?.escapePressed() }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: pressed) { escapeMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { pressed($0); return $0 }) { escapeMonitors.append(local) }
    }

    private func userUsedMouse(_ event: NSEvent) {
        let isMove = event.type == .mouseMoved || event.type == .leftMouseDragged
        let wantsMouse = !isMove || takeover.moved(x: event.deltaX, y: event.deltaY, at: event.timestamp)
        if wantsMouse { toolbox.cancelPremoves() }
        guard wantsMouse, taskRunning, halt.reason == nil,
              Takeover.isPossible(usedHands: usedHands, isWorking: worker != nil || !queue.isEmpty,
                                  isTalking: audio.isPlaying || saidAt.isFresh(within: 1)) else { return }
        log.info("user took the mouse")
        interruptByUser(.mouse)
        // Not over a reply that is still being read.
        if speaks || saidIsOld { overlay.showCaption("It’s all yours.", for: 2) }
    }

    // MARK: Typing

    /// The text box opened. What it says may change the task, and the keys must not mix.
    func pauseForTyping() {
        if taskRunning || localBusy { interruptByUser(.typing) }
    }

    /// A typed request. One made while connecting goes out as soon as the call is up.
    func submit(_ text: String) {
        // Prefetch AX and pre-move toward a named click target while
        // the model is still thinking; reversible, never a click.
        toolbox.notePartial(text, busy: worker != nil || localBusy)
        // Local/hybrid: typed commands go to the local model, call or not.
        if Settings.brain != .gemini { return runLocal(text) }
        guard isOnCall else { return }
        typedText = typedText.map { $0 + "\n" + text } ?? text
        if phase == .ready { sendTyped() }
    }

    private var sendingTyped = false
    private func sendTyped() {
        guard !sendingTyped else { return }
        sendingTyped = true
        let client = client
        Task {
            defer { sendingTyped = false }
            // A task stopped for this still has to report back first.
            await worker?.value
            await sendFrame()
            guard self.client === client, phase == .ready, let text = typedText else { return }
            typedText = nil
            halt.end()
            heardText = text
            heardIsOld = false
            audio.stopPlayback()
            client?.sendText(text)
        }
    }

    /// Panel Connect in local mode: is a server answering?
    func checkLocal() {
        Task {
            overlay.showCaption(await LocalBrain.reachable(), for: 5)
        }
    }

    /// Typed task on the local model: observe, ask, run tools, repeat.
    /// Same Toolbox as Gemini, so the confirm gate and undo still apply.
    private func runLocal(_ task: String) {
        // One agent at a time: hybrid typed commands used to run local
        // tools interleaved with a live Gemini batch. Queue, don't race.
        guard !localBusy, worker == nil else {
            guard localQueue.count < 3 else {
                return overlay.showCaption("Three tasks already queued — wait for one to finish.", for: 4)
            }
            localQueue.append(task)
            return overlay.showCaption("Queued — runs when the current task finishes.", for: 4)
        }
        onTask?()
        localBusy = true
        taskRunning = true
        usedHands = false
        updateMood()
        overlay.showCaption("Local model working…")
        localTask = Task { [weak self] in
            guard let self else { return }
            defer {
                localBusy = false
                taskRunning = false
                localTask = nil
                updateMood()
                if !localQueue.isEmpty { runLocal(localQueue.removeFirst()) }
                else { runNext() }
            }
            var messages: [[String: String]] = [
                ["role": "system", "content": LocalBrain.prompt],
                ["role": "user", "content": task],
            ]
            var retried = false
            var needObserve = true
            var step = 0
            while step < 12 {
                if Task.isCancelled { return overlay.showCaption("Stopped.", for: 3) }
                step += 1
                do {
                    // After a self-verifying batch (browser/file tools)
                    // the results already say what happened; capturing
                    // and reading the AX tree again is pure wait.
                    var shot: String? = nil
                    if needObserve {
                        let (frame, facts, needsPicture) = try await toolbox.observe(
                            after: ToolCall(id: "local", name: "wait", args: [:]))
                        let factsJSON = (try? JSONSerialization.data(withJSONObject: facts))
                            .map { String(decoding: $0, as: UTF8.self) } ?? "\(facts)"
                        messages.append(["role": "user",
                                         "content": "Screen: " + String(factsJSON.prefix(4000)) + ". Next JSON only."])
                        shot = needsPicture ? frame.flatMap { try? $0.jpeg() }?.base64EncodedString() : nil
                    }
                    if messages.count > 12 { messages.removeSubrange(2..<(messages.count - 8)) }
                    let text = try await LocalBrain.chat(messages: messages, shot: shot)
                    guard let reply = LocalBrain.parse(text) else {
                        if retried {
                            return overlay.showCaption(
                                "Local model gave no usable JSON — try a vision model.", for: 6)
                        }
                        retried = true
                        messages.append(["role": "user",
                                         "content": "Reply ONLY with the JSON object, no prose."])
                        step -= 1
                        continue
                    }
                    retried = false // one bad reply must not poison the task
                    if !reply.say.isEmpty, Settings.screenText {
                        overlay.showCaption(reply.say)
                    }
                    messages.append(["role": "assistant", "content": text])
                    if reply.done || reply.tools.isEmpty {
                        return overlay.showCaption(reply.say.isEmpty ? "Done." : reply.say, for: 6)
                    }
                    var results: [String] = []
                    var batchFailed = false
                    for (index, call) in reply.tools.enumerated() {
                        if Task.isCancelled { return overlay.showCaption("Stopped.", for: 3) }
                        if call.name == Toolbox.endCall {
                            return overlay.showCaption(reply.say.isEmpty ? "Done." : reply.say, for: 6)
                        }
                        if !Toolbox.handsOff.contains(call.name) { usedHands = true }
                        do {
                            let body = try await toolbox.run(call, settleAfter: Toolbox.settlesInBatch(call, isLast: index == reply.tools.count - 1))
                            let result = body["result"] as? String ?? "done"
                            results.append("\(call.name): \(String(result.prefix(4000)))")
                            if result == "cancelled" {
                                return overlay.showCaption("Cancelled.", for: 4)
                            }
                            // Failed step stops the batch, like Gemini:
                            // the next step must not send/pay/delete anyway.
                            if ToolResult.failed(result) {
                                batchFailed = true
                                break
                            }
                        } catch {
                            results.append("\(call.name): error: \(error.localizedDescription)")
                            batchFailed = true
                            break
                        }
                    }
                    needObserve = batchFailed
                        || !(reply.tools.last.map { Toolbox.changesNothing.contains($0.name) } ?? true)
                    messages.append(["role": "user",
                                     "content": "Results: " + results.joined(separator: " | ")])
                    if step == 12 { overlay.showCaption("Stopped after 12 steps.", for: 6) }
                } catch is CancellationError {
                    return overlay.showCaption("Stopped.", for: 3)
                } catch {
                    if Task.isCancelled { return overlay.showCaption("Stopped.", for: 3) }
                    return overlay.showCaption(
                        "Local failed: \(error.localizedDescription) — is Ollama running?", for: 8)
                }
            }
        }
    }

    func setQuiet(_ on: Bool) {
        guard isOnCall, on != quiet else { return }
        if on {
            audio.stop()
            beQuiet()
        } else {
            endQuiet()
            startMic()
        }
        voiceOutputChanged()
    }

    private static let silence = Data(count: 32000)
    private func beQuiet() {
        quiet = true
        // Silence keeps the connection alive and lets due reconnects happen, as the mic would.
        // Cached: a fresh 32 KB buffer + detector every second was
        // pure allocation (bench/cont14-mac.js).
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.heard(Self.silence, SpeechDetector()) }
        }
        RunLoop.main.add(timer, forMode: .common)
        quietTimer = timer
    }

    private func endQuiet() {
        quietTimer?.invalidate()
        quietTimer = nil
        quiet = false
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    // MARK: Voice and text

    /// Whether replies are spoken right now.
    private var speaks: Bool { Settings.voiceOutput && !quiet }

    func voiceOutputChanged() {
        if speaks { overlay.hideCaption() } else { audio.stopPlayback() }
        saidIsOld = true
        // The modality is fixed when connecting, so switching it takes a new connection.
        if wantedOutput != output { reconnectWhenIdle = true }
    }

    /// The voice is fixed per connection too, and a resumed one falls back to the old voice,
    /// so this starts a fresh one and hands it the history. During a call the new voice says
    /// something, so the user hears what they picked.
    func cursorColorChanged() { overlay.refreshCursorColor() }

    func voiceChanged() {
        voiceIsNew = true
        guard isOnCall, output == .audio, speaks else { return }
        introduceVoice = true
        reconnectWhenIdle = true
    }

    private var wantedOutput: OutputModality { speaks || textRefused ? .audio : .text }

    private func dropConnection() {
        client?.close()
        client = nil
        queue = []
        worker?.cancel()
        taskRunning = false
        halt = Halt()
        toolbox.computer.releaseAll()
        audio.stopPlayback()
        reconnectWhenIdle = false
        hangUpAfterReply = false
        // Whatever comes next is a new exchange, even if the last one was cut short.
        heardIsOld = true
        saidIsOld = true
    }

    private func connect() {
        guard let key = Settings.apiKey else { return }
        reconnectTask?.cancel()
        dropConnection()
        phase = .connecting
        sentFingerprint = []
        output = wantedOutput
        if voiceIsNew {
            voiceIsNew = false
            resumeHandle = nil
        }
        startedFresh = resumeHandle == nil
        sessionTokens = 0
        let client = LiveClient()
        self.client = client
        client.onEvent = { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        client.connect(apiKey: key, output: output, voice: Settings.voice, tools: Toolbox.declarations, resumeHandle: resumeHandle, speed: Settings.speedMode)
        prewarmFrame = nil
        connectGeneration += 1
        let generation = connectGeneration
        Task { [weak self] in
            guard let frame = try? await Screen.capture(Screen.displayUnderPointer()) else { return }
            // A capture from a dead connection landing in the next
            // one showed the model a screen that no longer existed.
            guard let self, self.connectGeneration == generation else { return }
            self.prewarmFrame = (frame, Date())
        }
    }

    private func fail(_ message: String) {
        stop()
        phase = .failed(message)
        waitForWakeWord()
        overlay.showCaption(message, for: 10)
    }

    private func connectionClosed(_ failure: LiveFailure) {
        let wasReady = phase == .ready
        log.error("session closed: \(failure.detail, privacy: .public)")
        dropConnection()
        if failure.kind == .modalityRefused, output == .text {
            // gemini-4-live answers only in audio today. Show the transcript of that instead.
            textRefused = true
            return connect()
        }
        if failure.needsUser {
            fail(failure.message)
            if failure.kind == .invalidKey { onKeyRejected?(failure.message) }
            return
        }
        // A stale resume handle fails setup; the next try starts a fresh conversation.
        if !wasReady { resumeHandle = nil }
        failedAttempts += 1
        if failure.kind == .unknown, failedAttempts >= 5 {
            fail(failure.detail.isEmpty ? "Gemini keeps closing the session. Check the key's plan in AI Studio." : failure.detail)
            return
        }
        phase = .connecting
        // The routine 10-minute reconnect takes a second and stays invisible; a call that
        // is really gone takes the pointer with it.
        if failedAttempts == 2 {
            overlay.hidePointer()
            overlay.showCaption(failure.message, for: 6)
        }
        let delay = failedAttempts == 1 ? 0.3 : min(60, pow(2, Double(failedAttempts - 1)))
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
            guard !Task.isCancelled else { return }
            self?.connect()
        }
    }

    private func reconnectIfDue() {
        guard reconnectWhenIdle, phase == .ready, worker == nil, queue.isEmpty, !audio.isPlaying,
              Date().timeIntervalSince(lastSpeechAt) > 2 else { return }
        connect()
    }

    // MARK: Events from Gemini

    private func handle(_ event: LiveEvent) {
        switch event {
        case .ready:
            phase = .ready
            overlay.show()
            if announceReady {
                announceReady = false
                overlay.showCaption("Ready. Just talk to me. Esc stops me.", for: 5)
            }
            if startedFresh { client?.sendHistory(history) }
            if introduceVoice {
                introduceVoice = false
                client?.sendText("(The user just picked this voice for you. Say one short sentence so they can hear it, in the language you have been speaking.)")
            }
            if wasCalled, !wake.heardMore, Date().timeIntervalSince(lastSpeechAt) > 0.5 {
                // A name alone has no language, and from its sound Gemini picks one at random.
                // Only the wake phrase goes; anything said since stays queued.
                wakeAudio = []
                client?.sendText("(The user called you by your name and is waiting. Say exactly \"Yes?\" and nothing else.)")
            }
            wasCalled = false
            wake.reset()
            // Speech first, picture second: capturing first delayed the
            // user's actual words reaching Gemini by the capture time.
            flushMic()
            if typedText != nil { sendTyped() }
            // First picture + context at once: a model that starts blind
            // talks instead of opening things. Prewarmed during connect
            // when still fresh; a stale one would mislead, recapture.
            if let prewarmFrame, prewarmFrame.at.isFresh(within: 3) {
                self.prewarmFrame = nil
                Task { await sendFrame(prewarmFrame.frame) }
            } else {
                Task { await sendFrame() }
            }
            let current = client
            Task { [weak self] in
                // Only a connection that lasts clears the failure count, or a
                // session that dies right after setup would be retried at full speed.
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self, let current, self.client === current else { return }
                self.failedAttempts = 0
            }
        case .audio(let pcm):
            if speaks { audio.play(pcm) }
        case .outputText(let text):
            saidText = saidIsOld ? text : saidText + text
            // A long reply grew without bound and every caption
            // resize walked it; the tail is what is shown/read.
            if saidText.utf8.count > 4000 { saidText = String(saidText.suffix(4000)) }
            saidIsOld = false
            saidAt = Date()
            heardIsOld = true
            if Settings.screenText { overlay.showCaption(saidText) }
        case .inputText(let text):
            if heardIsOld { instantFired = instantFired.filter { $0.value.isFresh(within: 20) } }
            heardText = heardIsOld ? text : heardText + text
            // Unbounded, and fastPath rescans it per chunk: a long
            // turn went quadratic (bench/cont18-mac.js). Tail only,
            // like saidText; intents live in the newest words.
            if heardText.utf8.count > 4000 {
                heardText = String(heardText.suffix(4000))
            }
            heardIsOld = false
            halt.heardWords(at: Self.now)
            fastPath(heardText)
            // Speech too quiet for the local detector still deserves a fresh look.
            if Date().timeIntervalSince(lastFrameAt) > 2 { sendFrameSoon() }
        case .interrupted:
            if worker == nil { taskRunning = false }
            audio.stopPlayback()
            overlay.hideCaption()
            saidIsOld = true
        case .turnComplete:
            if !saidIsOld {
                history = (history + [Exchange(heard: heardText, said: saidText)]).suffix(12)
            }
            saidIsOld = true
            heardIsOld = true
            if worker == nil, queue.isEmpty {
                taskRunning = false
                halt.end()
                // The model can forget a key_up or mouse_up, and Cmd would stay down for the user.
                toolbox.computer.releaseAll()
                toolbox.parkCursor()
            }
            if Settings.screenText { overlay.hideCaption(after: Overlay.readingSeconds(saidText)) }
            if hangUpAfterReply { hangUpOnceQuiet() }
        case .toolCalls(let calls):
            if let modelClock { Clocks.end("model", modelClock); self.modelClock = nil }
            saidIsOld = true
            heardIsOld = true
            if !taskRunning {
                taskRunning = true
                usedHands = false
                takeover.taskStarted(at: Self.now)
            }
            // A looping model queued batches without bound; past
            // eight the screen they were planned for is gone anyway.
            if queue.count < 8 { queue.append(calls) }
            runNext()
        case .toolCallsCancelled(let ids):
            // Ids for batches already answered leaked into the set
            // for the rest of the call.
            let live = Set(running.map(\.id) + queue.joined().map(\.id))
            cancelledCalls.formUnion(ids.filter { live.contains($0) })
            // A cancelled queued batch used to run anyway: only its
            // response was suppressed. Drop it from the queue, and
            // only interrupt the worker if it is running those calls.
            queue = queue.map { batch in batch.filter { !ids.contains($0.id) } }
                .filter { !$0.isEmpty }
            if running.contains(where: { ids.contains($0.id) }) {
                worker?.cancel()
            }
            if worker == nil, queue.isEmpty { taskRunning = false }
            hangUpAfterReply = false
        case .resumeHandle(let handle):
            resumeHandle = handle
        case .goAway:
            reconnectWhenIdle = true
        case .usage(let total):
            // totalTokenCount is cumulative for the session; count the delta.
            if total > sessionTokens {
                quotaLeft = Settings.addQuotaTokens(total - sessionTokens)
                sessionTokens = total
            }
        case .closed(let failure):
            connectionClosed(failure)
        }
    }

    // MARK: Microphone and screen

    private func heard(_ pcm: Data, _ detector: SpeechDetector) {
        if isWaiting { return wake.hear(pcm, isSound: detector.isSound) }
        guard phase == .ready || phase == .connecting else { return }
        if wasCalled { wake.hear(pcm, isSound: detector.isSound) }
        // Always, tools/voice/observe/confirm included: with echo
        // cancelling the chunk is clean, without it AudioIO zeroes the
        // chunk while Skyglide talks, so this ear never hears itself.
        if !quiet { localPartials.hear(pcm, isSound: detector.isSound) }
        // Continuous while connected: no gate tail to cut a sentence, no
        // detector threshold to swallow quiet speech. The server's own
        // voice detection ends turns and hears barge-ins. While the
        // connection is down the audio queues instead of dropping.
        // Quiet mode's synthetic silence is only a keep-alive: send it
        // live or not at all, never queue a burst of it.
        if quiet {
            if phase == .ready { client?.sendAudio(pcm) }
        } else if phase == .ready, micQueue.isEmpty, wakeAudio.isEmpty, let client {
            // Hot path: push+drain allocated an array per 50 ms chunk
            // just to hand the same chunk straight back.
            client.sendAudio(pcm)
        } else {
            micQueue.push(pcm)
            flushMic()
        }
        if detector.isSpeech {
            Clocks.event("speech")
            // Walk AX while they talk (throttled inside), so a named
            // click resolves from cache the moment the command lands.
            toolbox.prefetchAX()
            // Barge-in: the user talking cuts the reply off at once, never
            // talks over them. Own voice can't trip this — the mic is echo
            // cancelled, or zeroed while playing (AudioIO).
            if audio.isPlaying { audio.stopPlayback(); overlay.hideCaption(); saidIsOld = true }
            lastSpeechAt = Date()
            halt.userIsSpeaking()
            // Diff frames while talking or working, not around the clock:
            // cheaper, and the idle screen stays private.
            sendFrameSoon()
        }
        // Mood at 10 Hz, not per chunk; speech still updates at once.
        if detector.isSpeech || Date().timeIntervalSince(lastMoodAt) > 0.1 {
            lastMoodAt = Date()
            updateMood()
        }
        reconnectIfDue()
    }

    /// Wake phrase first, then everything queued, in the order it was
    /// said. No-op until the connection is ready, so reconnects and the
    /// first connect share this one path.
    private func flushMic() {
        guard phase == .ready, let client else { return }
        wakeAudio.forEach { client.sendAudio($0) }
        wakeAudio = []
        micQueue.drain().forEach { client.sendAudio($0) }
    }

    private func sendFrameSoon() {
        // Diff-frame stream while speaking/working (~2.5fps fast, 1.4fps
        // balanced): unchanged frames drop by fingerprint, partial
        // changes send only the crop, so a still screen costs nothing.
        let gap = Settings.speedMode == .fast ? 0.4 : 0.7
        guard phase == .ready, !capturing, Date().timeIntervalSince(lastFrameAt) >= gap else { return }
        Task { await sendFrame() }
    }

    private func sendFrame() async {
        // Guard before capturing, not after: sendFrameSoon checked
        // `capturing` while the capture itself ran unguarded, so
        // speech chunks stacked duplicate captures.
        guard !capturing else { return }
        capturing = true
        lastFrameAt = Date()
        defer { capturing = false }
        guard let frame = try? await Screen.capture(Screen.displayUnderPointer()) else { return }
        await sendFrame(frame, alreadyCapturing: true)
    }

    private func sendFrame(_ frame: Frame, alreadyCapturing: Bool = false) async {
        if alreadyCapturing { return await sendFrameBody(frame) }
        capturing = true
        defer { capturing = false }
        await sendFrameBody(frame)
    }

    private func sendFrameBody(_ frame: Frame) async {
        toolbox.bounds = frame.bounds
        lastFrameAt = Date()
        // Region zoom the model asked for: send that crop upscaled by the
        // model-side resize, even if the screen itself did not change.
        if client != nil, let zoom = toolbox.takePendingRegion() {
            if let jpeg = await Task.detached { frame.jpeg(crop: zoom) }.value {
                sentFingerprint = frame.fingerprint
                client?.sendText("[Zoomed region: x \(Int(zoom.minX * 999))...\(Int(zoom.maxX * 999)), y \(Int(zoom.minY * 999))...\(Int(zoom.maxY * 999)) of the full screen. Coordinates for click/type are still full-screen 0-999.]")
                client?.sendFrame(jpeg)
                return
            }
            // Encode failed: zoom stays queued for the next frame,
            // and this turn still gets the diff picture below.
            toolbox.restorePendingRegion(zoom)
        }
        // The same picture again would only add tokens that every later turn pays for.
        let fingerprint = frame.fingerprint
        let (changed, region) = Frame.diff(fingerprint, sentFingerprint)
        guard changed else { return }
        sentFingerprint = fingerprint
        // Diff frames: when only part of the screen moved, send just that
        // crop (labelled with where it sits) instead of the whole picture.
        if let region, let jpeg = await Task.detached { frame.jpeg(crop: region) }.value {
            client?.sendText("[Screen update: only the region x \(Int(region.minX * 999))...\(Int(region.maxX * 999)), y \(Int(region.minY * 999))...\(Int(region.maxY * 999)) changed; the next image is that crop, coordinates still 0-999 on the full screen.]")
            client?.sendFrame(jpeg)
        } else if let jpeg = try? await Task.detached { try frame.jpeg() }.value {
            client?.sendFrame(jpeg)
        }
    }

    // MARK: Instant start

    /// Act on the first clear intent in the partial transcript, while the
    /// user is still talking. Fires queue through the same worker as
    /// model batches, so steps stay serial and Esc still stops them.
    private func fastPath(_ partial: String) {
        let cleaned = Instant.clean(partial)
        if let lastPartial, lastPartial.text == cleaned,
           lastPartial.at.isFresh(within: 1.5) { return }
        lastPartial = (cleaned, Date())
        let clock = Clocks.begin("partial")
        defer { Clocks.end("partial", clock) }
        let began = Date()
        defer {
            let ms = Date().timeIntervalSince(began) * 1000
            if ms > 25 { log.error("instant parse+dispatch \(ms, format: .fixed(precision: 1), privacy: .public) ms over 25 ms target") }
        }
        if Instant.isStop(partial, cleaned: cleaned), worker != nil || !queue.isEmpty {
            toolbox.cancelPremoves()
            interruptByUser(.escape)
            return
        }
        // Pre-move toward a named click target + AX prefetch, in
        // parallel with the model hearing the rest of the sentence.
        toolbox.notePartial(partial, busy: worker != nil || !queue.isEmpty || localBusy, cleaned: cleaned)
        // Age-check the intent's own key (a stale entry must not block
        // the same command a minute later) and prune the whole map
        // only when it grows: filtering it on every partial was O(n)
        // bookkeeping per transcript chunk.
        if instantFired.count > 32 {
            instantFired = instantFired.filter { $0.value.isFresh(within: 20) }
        }
        let now = Date()
        for intent in Instant.parseIntents(partial, cleaned: cleaned)
        where instantFired[intent.key].map({ !$0.isFresh(within: 20, now: now) }) ?? true {
            // A growing search query refires as it grows, but cap it.
            if intent.key.hasPrefix("search:") {
                searchFiredAt.removeAll { !$0.isFresh(within: 20, now: now) }
                if searchFiredAt.count >= 3 { continue }
                searchFiredAt.append(now)
            }
            instantFired[intent.key] = now
            // Model batches cap at 8; instant fires queued without
            // bound behind a busy worker, acting on a stale screen.
            guard queue.count < 8 else { continue }
            instantCount += 1
            log.info("instant \(intent.key, privacy: .public)")
            if !taskRunning { taskRunning = true; usedHands = false; takeover.taskStarted(at: Self.now) }
            queue.append([ToolCall(id: "instant-\(instantCount)", name: intent.tool,
                                   args: intent.args)])
            runNext()
        }
    }

    // MARK: Tool calls

    private func runNext() {
        // Local task owns the mouse/keyboard until it finishes (defer
        // in runLocal calls back here); never two drivers at once.
        guard worker == nil, !localBusy, !queue.isEmpty, let client else { return }
        let calls = queue.removeFirst()
        running = calls
        worker = Task { [weak self] in
            await self?.run(calls, for: client)
            self?.running = []
            self?.worker = nil
            self?.updateMood()
            if let self, self.queue.isEmpty, !self.localQueue.isEmpty {
                self.runLocal(self.localQueue.removeFirst())
            } else { self?.runNext() }
        }
        updateMood()
    }

    private func run(_ calls: [ToolCall], for client: LiveClient) async {
        guard !calls.isEmpty else { return }
        let ids = calls.map(\.id)
        var isStopped: Bool { ids.contains { halt.reason(for: $0) != nil } }
        if !isStopped {
            onTask?()
            if calls.contains(where: { !Toolbox.handsOff.contains($0.name) }) { usedHands = true }
        }
        let began = Date()
        var responses: [ToolResponse] = []
        var lastTried: ToolCall?
        var hasFailed = false
        for (index, call) in calls.enumerated() {
            log.info("tool \(call.name, privacy: .public)")
            if call.name == Toolbox.endCall {
                hangUpAfterReply = true
                responses.append(ToolResponse(id: call.id, name: call.name, body: ["result": "Hanging up now. If you already said goodbye, say nothing more."]))
                continue
            }
            // Steps after end_call must not run: the user said goodbye,
            // acting after that is acting without being asked.
            if hangUpAfterReply {
                responses.append(ToolResponse(id: call.id, name: call.name, body: ["result": "error: not done, because the call ended"]))
                continue
            }
            var body: [String: Any]
            do {
                try Task.checkCancellation()
                if halt.reason(for: call.id) != nil { throw CancellationError() }
                // It would hit whatever is there instead, like typing into the wrong app.
                if hasFailed { throw ActionError("Not done, because the step before it failed.") }
                lastTried = call
                if cancelledCalls.contains(call.id) {
                    throw CancellationError()
                } else if !call.id.hasPrefix("instant-"), Instant.isDupe(call, fired: instantFired) {
                    // Already opened instantly while the user spoke.
                    body = ["result": "already done instantly while the user was speaking; continue from the current screen, do not reopen"]
                } else {
                    body = try await toolbox.run(call, settleAfter: Toolbox.settlesInBatch(call, isLast: index == calls.count - 1))
                }
                // Cancelled confirm / not found / ambiguous: the next
                // step (send/pay/delete) must not run anyway.
                if let raw = body["result"] as? String, ToolResult.failed(raw) {
                    hasFailed = true
                }
            } catch is CancellationError {
                toolbox.computer.releaseAll()
                body = ["error": "Cancelled"]
            } catch {
                body = ["error": error.localizedDescription]
                hasFailed = true
            }
            responses.append(ToolResponse(id: call.id, name: call.name, body: body))
            // Stream read-only results out as they land (SILENT): the
            // model absorbs them while the rest of the batch executes,
            // instead of everything arriving after the slowest step.
            // Mutating BLOCKING results wait for the batch-final observe
            // so the model never chains past a change it hasn't seen.
            if index < calls.count - 1, Instant.readOnly.contains(call.name),
               !call.id.hasPrefix("instant-"), self.client === client,
               !cancelledCalls.contains(call.id) {
                var early = responses[responses.count - 1]
                early.scheduling = "SILENT"
                client.sendToolResponses([early])
                responses[responses.count - 1].body["streamed"] = true
            }
        }

        // A failed step always earns the picture (JS parity): gating on the
        // last tool alone meant [click fails, write] observed nothing.
        let isInstant = calls.allSatisfy { $0.id.hasPrefix("instant-") }
        // A queued next batch means the model already planned past this
        // screen; observing now only delays its first action. The next
        // batch observes after itself.
        if !Task.isCancelled, !isStopped, !hangUpAfterReply, !isInstant, queue.isEmpty,
           let lastTried, let last = calls.last,
           hasFailed || !Toolbox.changesNothing.contains(last.name) {
            do {
                let (frame, facts, needsPicture) = try await toolbox.observe(after: lastTried)
                lastFrameAt = Date()
                if needsPicture, let frame, !responses.isEmpty {
                    responses[responses.count - 1].screenshot =
                        try await Task.detached { try frame.jpeg() }.value
                }
                if !facts.isEmpty { responses[responses.count - 1].body["screen"] = facts }
            } catch {
                responses[responses.count - 1].body["screenshot"] = "unavailable: \(error.localizedDescription)"
            }
        }

        defer { halt.answered(ids) }
        if isInstant {
            // No model call to answer; a diff frame shows what opened.
            if !Task.isCancelled { await sendFrame() }
            return
        }
        guard self.client === client else { return }
        var wanted = responses.filter {
            !cancelledCalls.contains($0.id) && $0.body["streamed"] as? Bool != true
        }
        // Everything streamed early (read-only batch): the final result
        // still needs its WHEN_IDLE wake-up, so resend just that one.
        if wanted.isEmpty, let last = responses.last,
           !cancelledCalls.contains(last.id) {
            var only = last
            only.body["streamed"] = nil
            wanted = [only]
        }
        // Subtract even when nothing is wanted: an all-cancelled batch
        // used to leak its ids into the set for the rest of the call.
        cancelledCalls.subtract(ids)
        guard !wanted.isEmpty else { return }
        for i in wanted.indices {
            if let reason = halt.reason(for: wanted[i].id) { wanted[i].body["error"] = reason.rawValue }
        }
        // Keeps the reply in the user's language, and the request in view when a long task
        // pushes the original out of the compressed context.
        if !heardText.isEmpty { wanted[wanted.count - 1].body["user_said"] = heardText }
        for i in wanted.indices {
            wanted[i].scheduling = Instant.scheduling(for: wanted[i].name,
                                                      isLast: i == wanted.count - 1)
        }
        log.info("took \(Date().timeIntervalSince(began), format: .fixed(precision: 2), privacy: .public) s")
        client.sendToolResponses(wanted)
        modelClock = Clocks.begin("model")
        if hangUpAfterReply {
            // In case no goodbye comes.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                guard let self, self.client === client, self.hangUpAfterReply else { return }
                self.hangUpOnceQuiet()
            }
        }
    }

    private func hangUpOnceQuiet() {
        hangUpAfterReply = false
        let current = client
        Task { [weak self] in
            while let self, self.client === current, self.audio.isPlaying { try? await Task.sleep(nanoseconds: 100_000_000) }
            guard let self, let current, self.client === current else { return }
            self.hangUp()
        }
    }

    /// Esc stops the task and the voice; Esc again right after hangs up.
    private func escapePressed() {
        switch escapeKey.press(at: Self.now, busy: taskRunning || localBusy || audio.isPlaying,
                               connected: isOnCall || localBusy) {
        case .stop: interruptByUser(.escape)
        case .disconnect: log.info("esc twice, hanging up"); hangUp()
        case .ignore: break
        }
    }

    private func interruptByUser(_ reason: Halt.Reason) {
        toolbox.cancelPremoves()
        overlay.cancelConfirm()
        if localBusy { localTask?.cancel() }
        guard taskRunning || audio.isPlaying else { return }
        if taskRunning {
            halt.stop(reason, calls: (running + queue.joined()).map(\.id), at: Self.now)
            worker?.cancel()
        }
        guard reason.silences else { return }
        audio.stopPlayback()
        overlay.hideCaption()
    }

    private func updateMood() {
        overlay.level = CGFloat(audio.level)
        if phase == .ready || phase == .connecting || localBusy { overlay.showStop() } else { overlay.hideStop() }
        if phase != .ready { overlay.mood = .offline }
        else if worker != nil { overlay.mood = .working }
        else if lastSpeechAt.isFresh(within: 0.6) { overlay.mood = .hearing }
        else { overlay.mood = .listening }
    }
}
