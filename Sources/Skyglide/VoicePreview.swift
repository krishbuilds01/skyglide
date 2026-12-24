import AVFoundation
import Combine
import Foundation

/// Plays a short sample in a Gemini voice, so picking one isn't guesswork.
/// Uses the free Gemini TTS model with the user's own key; each voice is
/// fetched once and cached for the session.
@MainActor
final class VoicePreview: ObservableObject {
    static let shared = VoicePreview()
    @Published private(set) var cached: Set<Voice> = []
    private var player: AVAudioPlayer?
    private var cache: [Voice: Data] = [:]
    private var prefetching = false
    private var playGeneration = 0
    private var inFlight: [Voice: Task<Data?, Never>] = [:]

    private var folder: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Skyglide/voice-previews", isDirectory: true)
    }

    /// Fetches every voice once in the background, so previews feel prebuilt:
    /// first panel open warms the disk cache, every click after is instant.
    static func prefetchAll() { shared.prefetch() }

    private func prefetch() {
        guard !prefetching else { return }
        prefetching = true
        Task {
            // One at a time, selected first: six parallel TTS calls hit the
            // free-tier rate limit and some voices never loaded.
            let ordered = [Settings.voice] + Voice.allCases.filter { $0 != Settings.voice }
            for voice in ordered { _ = await fetch(voice) }
            prefetching = false
        }
    }

    func isCached(_ voice: Voice) -> Bool {
        if cached.contains(voice) || cache[voice] != nil { return true }
        // Existence alone marked a truncated/huge file cached; the
        // fetch path then refetched while the panel showed ready.
        // Size plus the first bytes: a same-size corrupt file
        // showed ready and never played.
        let file = folder.appendingPathComponent("\(voice.rawValue).wav")
        let size = (try? FileManager.default.attributesOfItem(
            atPath: file.path))?[.size] as? Int ?? 0
        guard size > 44, size <= 3_000_000,
              let handle = try? FileHandle(forReadingFrom: file),
              let head = try? handle.read(upToCount: 12),
              Self.isPlayable(head) else { return false }
        try? handle.close()
        cached.insert(voice)
        return true
    }

    /// WAV, ID3 MP3, or a bare MP3 frame sync. The frame-sync case
    /// was cached to disk, then failed the RIFF/ID3 check on every
    /// later launch and refetched forever.
    nonisolated static func isPlayable(_ data: Data) -> Bool {
        (data.count >= 12
            && data.prefix(4) == Data("RIFF".utf8)
            && data[8..<12] == Data("WAVE".utf8))
            || data.prefix(3) == Data("ID3".utf8)
            || (data.count >= 2 && data[0] == 0xFF
                && [0xFB, 0xF3, 0xF2].contains(data[1]))
    }

    static func play(_ voice: Voice) async {
        // Rapid picks: the slower fetch used to play last, over the
        // voice the user actually settled on.
        shared.playGeneration += 1
        // The old voice kept talking over the new pick's fetch.
        shared.player?.stop()
        let generation = shared.playGeneration
        if let wav = await shared.fetch(voice),
           generation == shared.playGeneration {
            shared.playWav(wav)
        }
    }

    private func fetch(_ voice: Voice) async -> Data? {
        // Prefetch + a click on the same voice fetched it twice.
        if let running = inFlight[voice] { return await running.value }
        let task = Task { await fetchWithRetry(voice) }
        inFlight[voice] = task
        let result = await task.value
        inFlight[voice] = nil
        return result
    }

    private func fetchWithRetry(_ voice: Voice) async -> Data? {
        // Retry: free-tier TTS rate-limits bursts; a voice that failed once
        // usually lands on the second or third try.
        for attempt in 0..<3 {
            let (wav, retryable) = await fetchOnce(voice)
            if let wav { return wav }
            // A bad key or blocked reply fails the same way every time;
            // retrying it three times only burns free-tier quota slowly.
            if !retryable { return nil }
            if attempt < 2 { try? await Task.sleep(for: .seconds(2 * (attempt + 1))) }
        }
        return nil
    }

    /// (wav, worth retrying). Permanent failures say so instead of looping.
    private func fetchOnce(_ voice: Voice) async -> (Data?, Bool) {
        if let hit = cache[voice] { cached.insert(voice); return (hit, true) }
        let file = folder.appendingPathComponent("\(voice.rawValue).wav")
        // A truncated/corrupt cache file was trusted forever and the
        // voice simply never played. WAV magic + a real payload or refetch.
        // Size first: a corrupt multi-GB cache file was read whole.
        let size = (try? FileManager.default.attributesOfItem(
            atPath: file.path))?[.size] as? Int ?? 0
        if size > 44, size <= 3_000_000,
           let saved = try? Data(contentsOf: file), saved.count > 44,
           Self.isPlayable(saved) {
            cache[voice] = saved
            cached.insert(voice)
            return (saved, true)
        }
        guard let key = Settings.apiKey,
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-preview-tts:generateContent")
        else { return (nil, false) }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        // Header, not ?key= in the URL (logs/proxies keep URLs).
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "contents": [["parts": [["text": "Hi, I'm Skyglide."]]]],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": voice.rawValue]]],
            ],
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await URLSession.shared.data(for: request)
        else { return (nil, true) }
        // A giant body retried three times is three giant bodies.
        guard data.count <= 4_000_000 else { return (nil, false) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // Only timeouts, rate limits and server errors heal on a
        // retry; a 404 model or 400 request fails identically.
        guard status == 200 else {
            return (nil, status == 408 || status == 429
                || (500...599).contains(status))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              // Audio part need not be first; a text part ahead of it
              // read as a permanent failure.
              let inline = parts.compactMap({ $0["inlineData"] as? [String: Any] }).first,
              let base64 = inline["data"] as? String,
              base64.count <= 3_200_000,
              let wav = Self.audioData(base64: base64,
                                       mime: inline["mimeType"] as? String)
        else { return (nil, false) } // blocked/empty reply: same answer on retry
        cache[voice] = wav
        cached.insert(voice)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Atomic: a quit mid-write left a truncated cache file.
        try? wav.write(to: file, options: .atomic)
        return (wav, true)
    }

    private func playWav(_ data: Data) {
        player?.stop()
        player = try? AVAudioPlayer(data: data)
        player?.play()
    }

    /// Gemini TTS returns raw 24 kHz 16-bit mono PCM; wrap it as WAV
    /// to play. A reply already carrying WAV/MP3 (mimeType says so)
    /// wrapped as PCM played as noise; base64 with line breaks
    /// failed the strict decoder outright.
    nonisolated static func audioData(base64: String, mime: String?) -> Data? {
        // Whitespace breaks are fine; anything else outside the
        // alphabet means the field was not audio. The lenient
        // decoder silently dropped garbage and played the rest.
        let cleaned = base64.filter { !$0.isWhitespace }
        var padding = 0
        for character in cleaned {
            if character == "=" {
                padding += 1
                guard padding <= 2 else { return nil }
            } else {
                guard padding == 0, character.isASCII,
                      character.isLetter || character.isNumber
                        || character == "+" || character == "/"
                else { return nil }
            }
        }
        // Missing padding is a truncation some encoders make;
        // Foundation's decoder rejects it outright.
        var padded = cleaned
        if padding == 0 {
            while padded.count % 4 != 0 { padded += "=" }
        }
        guard cleaned.count >= 4, cleaned.count % 4 != 1,
              let raw = Data(base64Encoded: padded),
              raw.count > 1, raw.count <= 2_400_000 else { return nil }
        // Magic beats mime: a WAV reply with a PCM mime was wrapped
        // again and played as noise, and PCM with a wav mime was
        // handed to the player headerless. A 1-byte "PCM" cached
        // as a 44-byte silent WAV forever.
        if isPlayable(raw) { return raw }
        _ = mime // a lying mime no longer decides the container
        return wavData(pcm: raw)
    }

    private nonisolated static func wavData(pcm raw: Data) -> Data {
        // Odd trailing byte is half a sample; UInt32 sizes below
        // trapped on a giant payload.
        let pcm = raw.count % 2 == 1 ? raw.dropLast() : raw
        var header = Data()
        func append(_ string: String) { header.append(Data(string.utf8)) }
        func append32(_ value: UInt32) { var v = value.littleEndian; header.append(Data(bytes: &v, count: 4)) }
        func append16(_ value: UInt16) { var v = value.littleEndian; header.append(Data(bytes: &v, count: 2)) }
        append("RIFF"); append32(UInt32(36 + pcm.count)); append("WAVE")
        append("fmt "); append32(16); append16(1); append16(1)
        append32(24000); append32(48000); append16(2); append16(16)
        append("data"); append32(UInt32(pcm.count))
        return header + pcm
    }
}
