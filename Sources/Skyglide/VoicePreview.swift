import AVFoundation
import Foundation

/// Plays a short sample in a Gemini voice, so picking one isn't guesswork.
/// Uses the free Gemini TTS model with the user's own key; each voice is
/// fetched once and cached for the session.
@MainActor
enum VoicePreview {
    private static var player: AVAudioPlayer?
    private static var cache: [Voice: Data] = [:]

    static func play(_ voice: Voice) async {
        if let cached = cache[voice] {
            playWav(cached)
            return
        }
        guard let key = Settings.apiKey,
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-preview-tts:generateContent?key=\(key)")
        else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "contents": [["parts": [["text": "Hi, I'm Skyglide. Just talk, and I'll do it."]]]],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": voice.rawValue]]],
            ],
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let inline = parts.first?["inlineData"] as? [String: Any],
              let base64 = inline["data"] as? String,
              let pcm = Data(base64Encoded: base64)
        else { return }
        let wav = wavData(pcm: pcm)
        cache[voice] = wav
        playWav(wav)
    }

    private static func playWav(_ data: Data) {
        player?.stop()
        player = try? AVAudioPlayer(data: data)
        player?.play()
    }

    /// Gemini TTS returns raw 24 kHz 16-bit mono PCM; wrap it as WAV to play.
    private static func wavData(pcm: Data) -> Data {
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
