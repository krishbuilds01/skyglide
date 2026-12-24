import Foundation

struct ToolCall {
    let id: String
    let name: String
    let args: [String: Any]
}

struct ToolResponse {
    let id: String
    let name: String
    var body: [String: Any]
    /// The screen after the action. It has to travel inside the response: frames sent
    /// on the video stream while a tool call is open never reach the model.
    var screenshot: Data?
    /// SILENT / WHEN_IDLE for NON_BLOCKING tools; nil for BLOCKING ones.
    var scheduling: String?

    var json: [String: Any] {
        var json: [String: Any] = ["id": id, "name": name, "response": body]
        if let scheduling { json["scheduling"] = scheduling }
        if let screenshot {
            json["parts"] = [["inlineData": ["mimeType": "image/jpeg", "data": screenshot.base64EncodedString()]]]
        }
        return json
    }
}

struct LiveFailure: Error {
    enum Kind { case invalidKey, billing, modalityRefused, rateLimited, unavailable, timeout, network, unknown }
    let kind: Kind
    /// The server's own words, or "" when it closed without a reason.
    let detail: String

    /// Retrying can't fix these; the user has to do something first.
    var needsUser: Bool { kind == .invalidKey || kind == .billing }

    var message: String {
        switch kind {
        case .invalidKey: return "Gemini rejected the API key."
        case .billing:
            if detail.lowercased().contains("credits") { return "Your Gemini credits are used up. Top up in AI Studio." }
            return detail.isEmpty ? "Gemini Live needs a key with billing enabled." : detail
        case .modalityRefused: return detail
        case .rateLimited: return "Gemini rate limit hit. Retrying…"
        case .unavailable: return "Gemini is unavailable right now. Retrying…"
        case .timeout: return "Gemini took too long to connect. Retrying…"
        case .network: return "Can't reach Gemini. Retrying…"
        case .unknown: return detail.isEmpty ? "Gemini closed the session. Retrying…" : detail
        }
    }

    static func classify(_ raw: String) -> Kind {
        // Literal contains, same precedence: five regexes compiled
        // from scratch on every close to match fixed phrases. Head
        // only: a long detail was lowercased and scanned ~35 times.
        let text = String(raw.prefix(512)).lowercased()
        func has(_ phrases: [String]) -> Bool {
            phrases.contains(where: text.contains)
        }
        // Status codes as whole tokens: "1500 tokens" matched "500"
        // and "4290" matched "429", mislabelling the close.
        let codes = Set(text.split(whereSeparator: { !$0.isNumber }).map(String.init))
        if has(["api key not valid", "api_key not valid", "invalid api key",
                "api_key_invalid", "api key expired", "api key not found",
                "unauthenticated", "invalid authentication",
                "permission denied", "permission_denied",
                "unregistered callers"]) { return .invalidKey }
        if has(["response modalit"]) { return .modalityRefused }
        if has(["rate limit", "too many requests", "per minute",
                "requests per"]) { return .rateLimited }
        // Bare 401 retry-looped forever; only the user can fix it.
        // Bare 403 is PERMISSION_DENIED for a key; retrying looped.
        if codes.contains("401") || codes.contains("403") { return .invalidKey }
        if codes.contains("429") || has(["quota", "resource exhausted", "resource_exhausted",
                "billing", "credits", "prepayment", "free tier",
                "free-tier", "free_tier", "freetier", "paid tier",
                "paid-tier", "paid_tier", "paidtier"]) { return .billing }
        if codes.contains("503") || codes.contains("500")
            || has(["unavailable", "internal error", "try again later",
                    "deadline"]) { return .unavailable }
        return .unknown
    }
}

enum LiveEvent {
    case ready
    case audio(Data)
    case outputText(String)
    case inputText(String)
    case interrupted
    case turnComplete
    case toolCalls([ToolCall])
    case toolCallsCancelled([String])
    case resumeHandle(String)
    case goAway
    case usage(Int)
    case closed(LiveFailure)
}

/// One thing the user said and the reply to it.
struct Exchange {
    let heard: String
    let said: String
}

/// What Gemini answers with. The API takes exactly one per connection.
enum OutputModality: String { case audio = "AUDIO", text = "TEXT" }

/// One WebSocket connection to the Gemini Live API. Make a new one to reconnect.
/// Everything, callbacks included, runs on the main queue.
final class LiveClient: NSObject {
    static let model = "gemini-4-live"
    private static let endpoint = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
    private static let setupTimeout: TimeInterval = 15

    var onEvent: ((LiveEvent) -> Void)?
    private(set) var isReady = false

    private static let session = URLSession(configuration: .default, delegate: nil, delegateQueue: .main)
    private var task: URLSessionWebSocketTask?
    private var finished = false

    func connect(apiKey: String, output: OutputModality, voice: Voice, tools: [[String: Any]], resumeHandle: String?, speed: SpeedMode = .balanced) {
        // One connection per client: a second connect leaked the old
        // socket and both receive loops fed events.
        guard task == nil, !finished else { return }
        var url = URLComponents(string: Self.endpoint)!
        url.queryItems = [URLQueryItem(name: "key", value: apiKey)]

        // One shared session: a fresh ephemeral one paid a full TLS
        // handshake on every (routine ~10 min) reconnect.
        let session = Self.session
        let task = session.webSocketTask(with: url.url!)
        task.maximumMessageSize = 32 * 1024 * 1024
        self.task = task
        task.resume()
        receive()
        send(Self.setupMessage(output: output, voice: voice, tools: tools, resumeHandle: resumeHandle, speed: speed))

        DispatchQueue.main.asyncAfter(deadline: .now() + Self.setupTimeout) { [weak self] in
            guard let self, !self.isReady else { return }
            self.finish(LiveFailure(kind: .timeout, detail: ""))
        }
    }

    static func setupMessage(output: OutputModality, voice: Voice, tools: [[String: Any]], resumeHandle: String?, speed: SpeedMode = .balanced) -> [String: Any] {
        var generation: [String: Any] = [
            "responseModalities": [output.rawValue],
            // MEDIUM + 768px pictures: elements are exact and look_region
            // zooms for small text; HIGH cost encode+tokens on every look.
            "mediaResolution": "MEDIA_RESOLUTION_MEDIUM",
            // Fast default mode explicitly: no background thinking delay
            // before the first tool call (gemini-4-live thinking guide).
            "thinkingConfig": ["thinkingLevel": "MINIMAL"],
        ]
        if output == .audio { generation["speechConfig"] = ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": voice.rawValue]]] }
        var setup: [String: Any] = [
            "model": "models/\(model)",
            "generationConfig": generation,
            "systemInstruction": ["parts": [["text": Prompt.instruction]]],
            "tools": tools,
            // Lane 1 endpointing: server auto VAD on a continuous mic
            // stream, deliberately NOT manual activityStart/activityEnd
            // and no audioStreamEnd gate tail. Those would hand
            // endpointing and barge-in to our energy-only local detector:
            // a missed endpoint hangs the turn, a false one cuts the user
            // off, and a gate tail deafens quiet speech after every
            // pause. The mic streams while connected; the server hears
            // pauses, quiet words and barge-ins itself. LocalPartials
            // already acts on clear commands before the turn even ends.
            "realtimeInputConfig": [
                "automaticActivityDetection": [
                    "disabled": false,
                    // The mic is always open, and every false start interrupts a running
                    // task, so typing and background noise must not count as speech.
                    "startOfSpeechSensitivity": "START_SENSITIVITY_LOW",
                    "endOfSpeechSensitivity": "END_SENSITIVITY_HIGH",
                    // Silence before every reply is pure wait; the client
                    // fast-path already acts on partial transcription, and
                    // END_SENSITIVITY_HIGH ends turns eagerly.
                    "silenceDurationMs": speed == .fast ? 200 : 250,
                    // Keep the start of the first word ("open…") intact.
                    "prefixPaddingMs": 100,
                ],
            ],
            "inputAudioTranscription": [String: Any](),
            // Connections last ~10 minutes; the handle carries the conversation over.
            "sessionResumption": resumeHandle.map { ["handle": $0] } ?? [String: String](),
            // Lifts the 2-minute audio+video cap and keeps screenshots from piling
            // up in a context that is billed again on every turn.
            "contextWindowCompression": [
                "triggerTokens": "14000",
                "slidingWindow": ["targetTokens": "10000"],
            ],
        ]
        if output == .audio { setup["outputAudioTranscription"] = [String: Any]() }
        return ["setup": setup]
    }

    // MARK: Sending

    func sendAudio(_ pcm16k: Data) {
        // 20 chunks a second: building a dictionary and running
        // JSONSerialization over ~2 KB of base64 per chunk was pure
        // overhead on the mic path (bench/cont6-mac.js). The shape is
        // fixed and base64 needs no escaping, so write it directly.
        guard isReady else { return }
        sendRaw("{\"realtimeInput\":{\"audio\":{\"mimeType\":\"audio/pcm;rate=16000\",\"data\":\""
            + pcm16k.base64EncodedString() + "\"}}}")
    }

    /// Gives a fresh connection the conversation so far, without asking for a reply.
    func sendHistory(_ exchanges: [Exchange]) {
        guard isReady, !exchanges.isEmpty else { return }
        send(Self.historyMessage(exchanges))
    }

    static func historyMessage(_ exchanges: [Exchange]) -> [String: Any] {
        let turns = exchanges.suffix(40).flatMap { [(role: "user", text: $0.heard), (role: "model", text: $0.said)] }
            // Whitespace-only turns are empty turns to the API.
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { ["role": $0.role,
                    "parts": [["text": String($0.text.prefix(2000))]]] as [String: Any] }
        return ["clientContent": ["turns": turns, "turnComplete": false] as [String: Any]]
    }

    func sendText(_ text: String) {
        sendRealtime(["text": text])
    }

    func sendFrame(_ jpeg: Data) {
        guard isReady else { return }
        sendRaw("{\"realtimeInput\":{\"video\":{\"mimeType\":\"image/jpeg\",\"data\":\""
            + jpeg.base64EncodedString() + "\"}}}")
    }

    func sendToolResponses(_ responses: [ToolResponse]) {
        guard isReady else { return }
        send(["toolResponse": ["functionResponses": responses.map(\.json)]])
    }

    private func sendRealtime(_ input: [String: Any]) {
        guard isReady else { return }
        send(["realtimeInput": input])
    }

    private func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: data, encoding: .utf8) else { return }
        sendRaw(text)
    }

    private func sendRaw(_ text: String) {
        // A failed send always surfaces through receive() too, with the close reason.
        task?.send(.string(text)) { _ in }
    }

    /// Closes quietly: no .closed event.
    func close() {
        onEvent = nil
        finished = true
        isReady = false
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
    }

    private func finish(_ failure: LiveFailure) {
        guard !finished else { return }
        let handler = onEvent
        close()
        handler?(.closed(failure))
    }

    // MARK: Receiving

    private func receive() {
        task?.receive { [weak self] result in
            guard let self, !self.finished else { return }
            switch result {
            case .success(let message):
                switch message {
                case .data(let data): self.handle(data)
                case .string(let text): self.handle(Data(text.utf8))
                @unknown default: break
                }
                self.receive()
            case .failure:
                self.finish(self.closeFailure())
            }
        }
    }

    private func closeFailure() -> LiveFailure {
        let reason = task?.closeReason.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        if let code = task?.closeCode, code != .invalid {
            return LiveFailure(kind: LiveFailure.classify(reason), detail: reason)
        }
        return LiveFailure(kind: .network, detail: "")
    }

    private func handle(_ data: Data) {
        guard let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        for event in Self.parse(message) {
            if case .ready = event { isReady = true }
            onEvent?(event)
        }
    }

    /// One server message can carry several things at once, so this returns a list.
    static func parse(_ message: [String: Any]) -> [LiveEvent] {
        var events: [LiveEvent] = []
        if message["setupComplete"] != nil { events.append(.ready) }

        if let content = message["serverContent"] as? [String: Any] {
            if content["interrupted"] as? Bool == true { events.append(.interrupted) }
            if let text = (content["inputTranscription"] as? [String: Any])?["text"] as? String,
               !text.isEmpty {
                events.append(.inputText(String(text.prefix(8000))))
            }
            let parts = (content["modelTurn"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            for part in parts.prefix(64) {
                // Raw PCM only: an image part, or a WAV header, would
                // otherwise play as noise. Missing mime no longer passes.
                if let inline = part["inlineData"] as? [String: Any],
                   let mime = (inline["mimeType"] as? String)?
                    .trimmingCharacters(in: .whitespaces).lowercased(),
                   mime.hasPrefix("audio/pcm") || mime.hasPrefix("audio/l16"),
                   let base64 = inline["data"] as? String,
                   // ~60 s of 24 kHz PCM; bigger was decoded whole
                   // only for AudioIO.play to refuse it.
                   base64.count <= 3_900_000,
                   let pcm = Data(base64Encoded: base64), !pcm.isEmpty {
                    events.append(.audio(pcm))
                }
                if let text = part["text"] as? String, !text.isEmpty,
                   part["thought"] as? Bool != true {
                    events.append(.outputText(String(text.prefix(8000))))
                }
            }
            if let text = (content["outputTranscription"] as? [String: Any])?["text"] as? String,
               !text.isEmpty {
                events.append(.outputText(String(text.prefix(8000))))
            }
            if content["turnComplete"] as? Bool == true { events.append(.turnComplete) }
        }

        if let calls = (message["toolCall"] as? [String: Any])?["functionCalls"] as? [[String: Any]] {
            var seen: Set<String> = []
            let parsed = calls.prefix(20).compactMap { call -> ToolCall? in
                guard let id = call["id"] as? String, !id.isEmpty,
                      id.count <= 128,
                      seen.insert(id).inserted,
                      let rawName = call["name"] as? String,
                      rawName.count <= 64 else { return nil }
                // " Click " named no tool and the batch stalled.
                let name = LocalBrain.toolName(rawName)
                guard !name.isEmpty else { return nil }
                // Args as a JSON string ran the tool with empty
                // args (a click at 0,0); parse them like LocalBrain.
                var args = call["args"] as? [String: Any] ?? [:]
                if args.isEmpty, let raw = call["args"] as? String,
                   raw.count <= 20000,
                   let parsed = try? JSONSerialization.jsonObject(
                    with: Data(raw.utf8)) as? [String: Any] {
                    args = parsed
                }
                return ToolCall(id: id, name: name, args: args)
            }
            // An empty batch still flipped taskRunning and queued a no-op.
            if !parsed.isEmpty { events.append(.toolCalls(parsed)) }
        }
        if let ids = (message["toolCallCancellation"] as? [String: Any])?["ids"] as? [String] {
            var seenIDs: Set<String> = []
            let clean = ids.prefix(64).filter {
                !$0.isEmpty && $0.count <= 128 && seenIDs.insert($0).inserted
            }
            if !clean.isEmpty { events.append(.toolCallsCancelled(clean)) }
        }
        if let update = message["sessionResumptionUpdate"] as? [String: Any],
           update["resumable"] as? Bool == true,
           let handle = update["newHandle"] as? String, !handle.isEmpty,
           handle.count <= 4096 {
            events.append(.resumeHandle(handle))
        }
        if message["goAway"] != nil { events.append(.goAway) }
        if let total = (message["usageMetadata"] as? [String: Any])?["totalTokenCount"] as? Int,
           total >= 0, total <= 100_000_000 {
            events.append(.usage(total))
        }
        return events
    }

    // MARK: Key check

    /// Pasted from a terminal/.env: quotes, backticks and a
    /// GEMINI_API_KEY= / GOOGLE_API_KEY= prefix are not the key.
    static func cleanedKey(_ key: String) -> String {
        // Cap after leading whitespace: a key pasted behind
        // 4096 spaces cleaned to nothing and read as no key.
        var clean = Settings.trimmed(key, cap: 4096)
            .filter { !$0.isWhitespace }
        for prefix in ["EXPORTGEMINI_API_KEY=", "EXPORTGOOGLE_API_KEY=", "GEMINI_API_KEY=", "GOOGLE_API_KEY=", "API_KEY="]
        where clean.uppercased().hasPrefix(prefix) {
            clean = String(clean.dropFirst(prefix.count))
            break
        }
        while let first = clean.first, first == "\"" || first == "'" || first == "`" {
            clean.removeFirst()
        }
        while let last = clean.last, last == "\"" || last == "'" || last == "`"
                || last == ";" || last == "," {
            clean.removeLast()
        }
        return clean
    }

    /// Returns a problem to show the user, or nil when the key looks usable.
    static func checkKey(_ key: String) async -> String? {
        let clean = cleanedKey(key)
        guard !clean.isEmpty, clean.count <= 200 else {
            return "Paste your Gemini API key first."
        }
        var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model)")!)
        request.setValue(clean, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 10
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            // 429 means the key works and is merely limited right now;
            // refusing to save it trapped the user in setup.
            if status == 200 || status == 429 { return nil }
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let reason = (body?["error"] as? [String: Any])?["message"] as? String
            return reason.map { String($0.prefix(300)) }
                ?? "Gemini answered with HTTP \(status)."
        } catch {
            return "Couldn't reach Gemini: \(error.localizedDescription)"
        }
    }
}
