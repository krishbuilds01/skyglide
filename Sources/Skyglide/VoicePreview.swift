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
    private var inFlight: [Voice: Task<Data?, Never>] = [:]

    private var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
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
        let exists = FileManager.default.fileExists(
            atPath: folder.appendingPathComponent("\(voice.rawValue).wav").path)
        if exists { cached.insert(voice) }
        return exists
    }

    static func play(_ voice: Voice) async {
        if let wav = await shared.fetch(voice) { shared.playWav(wav) }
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
        if let saved = try? Data(contentsOf: file), saved.count > 44,
           saved.prefix(4) == Data("RIFF".utf8) {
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
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return (nil, true) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { return (nil, ![400, 401, 403].contains(status)) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              // Audio part need not be first; a text part ahead of it
              // read as a permanent failure.
              let inline = parts.compactMap({ $0["inlineData"] as? [String: Any] }).first,
              let base64 = inline["data"] as? String,
              let pcm = Data(base64Encoded: base64)
        else { return (nil, false) } // blocked/empty reply: same answer on retry
        let wav = wavData(pcm: pcm)
        cache[voice] = wav
        cached.insert(voice)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? wav.write(to: file)
        return (wav, true)
    }

    private func playWav(_ data: Data) {
        player?.stop()
        player = try? AVAudioPlayer(data: data)
        player?.play()
    }

    /// Gemini TTS returns raw 24 kHz 16-bit mono PCM; wrap it as WAV to play.
    private func wavData(pcm: Data) -> Data {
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
