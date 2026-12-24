import Foundation
import Security

/// A few of Gemini's prebuilt voices, under the names ChromePilot uses for them.
enum Voice: String, CaseIterable {
    case charon = "Charon", orus = "Orus", puck = "Puck", kore = "Kore", aoede = "Aoede", zephyr = "Zephyr"

    var title: String {
        switch self {
        case .charon: return "Sage"
        case .orus: return "Stone"
        case .puck: return "Joy"
        case .kore: return "Atlas"
        case .aoede: return "Melody"
        case .zephyr: return "Sunny"
        }
    }

    var character: String {
        switch self {
        case .charon: return "Smart"
        case .orus: return "Calm"
        case .puck: return "Happy"
        case .kore: return "Strong"
        case .aoede: return "Light"
        case .zephyr: return "Bright"
        }
    }
}

/// Cursor colours: light, except black. Black with white stroke is the default.
enum CursorColor: String, CaseIterable {
    case white, black, blue, green, red, lavender
    var title: String { rawValue.capitalized }
}

/// Action speed: balanced is the default, fast is quick.
enum SpeedMode: String, CaseIterable {
    case balanced, fast
    var title: String { rawValue.capitalized }
    var settleScale: Double { self == .fast ? 0.45 : 1 }
    // 1024px pictures cost encode+upload+image tokens on every look;
    // elements are exact and look_region zooms for small text.
    var screenshotSide: CGFloat { 768 } // diff frames + exact elements; look_region zooms
}

/// Which brain answers typed commands, same three choices as Windows/Linux:
/// Gemini voice, a local LLM (typed only), or hybrid (talk to Gemini, type
/// for the local model).
enum Brain: String, CaseIterable {
    case gemini, local, hybrid
    var title: String {
        switch self {
        case .gemini: return "Voice"
        case .local: return "Typed"
        case .hybrid: return "Voice + typed"
        }
    }
    var label: String {
        switch self {
        case .gemini: return "Gemini Live (voice)"
        case .local: return "Local LLM (typed)"
        case .hybrid: return "Hybrid"
        }
    }
}

/// User preferences. The API key lives in the Keychain, everything else in UserDefaults.
enum Settings {
    private static let defaults = UserDefaults.standard

    static func registerDefaults() {
        defaults.register(defaults: ["voiceOutput": true, "screenText": true, "echoCancellation": true])
    }

    /// On: Skyglide speaks. Off: it stays silent and its words appear under the cursor.
    static var voiceOutput: Bool {
        get { defaults.bool(forKey: "voiceOutput") }
        set { defaults.set(newValue, forKey: "voiceOutput") }
    }

    /// On: replies also appear as animated text on screen, Skydive-style.
    static var screenText: Bool {
        get { defaults.bool(forKey: "screenText") }
        set { defaults.set(newValue, forKey: "screenText") }
    }

    /// On: Apple's voice processing (echo cancelling + noise suppression
    /// + gain) so Skyglide does not hear itself. Off is the escape hatch
    /// for the devices it breaks on (Spatial Audio, some Bluetooth and
    /// aggregate outputs): playback then mutes the mic instead, as it
    /// already does when voice processing fails to start. Read when the
    /// audio engine starts, so it applies from the next connect.
    static var echoCancellation: Bool {
        get { defaults.bool(forKey: "echoCancellation") }
        set { defaults.set(newValue, forKey: "echoCancellation") }
    }

    static var speedMode: SpeedMode {
        get {
            // The old deliberate mode is gone; anyone saved on it lands on balanced.
            if defaults.string(forKey: "speedMode") == "deliberate" { defaults.set("balanced", forKey: "speedMode") }
            return defaults.string(forKey: "speedMode").flatMap(SpeedMode.init) ?? .balanced
        }
        set { defaults.set(newValue.rawValue, forKey: "speedMode") }
    }

    /// Estimated free-tier quota left today, 0...1. Google does not publish
    /// an exact daily Live limit or an API to read it, so this counts the
    /// tokens Gemini reports against a conservative daily budget.
    static let dailyTokenBudget = 1_000_000
    /// Cached day/count: usage events re-read UserDefaults three times.
    private static var quotaCache: (day: Double, tokens: Int)?
    private static func quotaState() -> (day: Double, tokens: Int) {
        let today = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        if let quotaCache, quotaCache.day == today { return quotaCache }
        // Clamped: a corrupt near-Int.max count overflowed on the
        // next addQuotaTokens and trapped at launch.
        let tokens = defaults.double(forKey: "quotaDay") == today
            ? min(max(0, defaults.integer(forKey: "quotaTokens")),
                  dailyTokenBudget) : 0
        quotaCache = (today, tokens)
        return (today, tokens)
    }
    static var quotaLeft: Double {
        max(0, 1 - Double(quotaState().tokens) / Double(dailyTokenBudget))
    }
    @discardableResult
    static func addQuotaTokens(_ tokens: Int) -> Double {
        let state = quotaState()
        // Capped: a wild token count overflowed Int and trapped.
        let total = min(dailyTokenBudget,
                        state.tokens + min(max(0, tokens),
                                           dailyTokenBudget))
        quotaCache = (state.day, total)
        defaults.set(state.day, forKey: "quotaDay")
        defaults.set(total, forKey: "quotaTokens")
        return max(0, 1 - Double(total) / Double(dailyTokenBudget))
    }

    static var brain: Brain {
        get { defaults.string(forKey: "brain").flatMap(Brain.init) ?? .gemini }
        set { defaults.set(newValue.rawValue, forKey: "brain") }
    }

    /// Local LLM server (Ollama or OpenAI-compatible) and model, typed mode.
    static var localURL: String {
        get { String((defaults.string(forKey: "localURL")
            ?? "http://127.0.0.1:11434").prefix(500)) }
        set { defaults.set(String(newValue.prefix(500)),
                           forKey: "localURL") }
    }
    static var localModel: String {
        get { String((defaults.string(forKey: "localModel")
            ?? "qwen2.5vl").prefix(200)) }
        set { defaults.set(String(newValue.prefix(200)),
                           forKey: "localModel") }
    }

    static var cursorColor: CursorColor {
        get { defaults.string(forKey: "cursorColor").flatMap(CursorColor.init) ?? .black }
        set { defaults.set(newValue.rawValue, forKey: "cursorColor") }
    }

    static var voice: Voice {
        get { defaults.string(forKey: "voice").flatMap(Voice.init) ?? .charon }
        set { defaults.set(newValue.rawValue, forKey: "voice") }
    }

    /// Whether saying the name connects a disconnected call. Off unless asked for, because
    /// it keeps the mic, and macOS's mic indicator, on after hanging up.
    static var wakeWord: Bool {
        get { defaults.bool(forKey: "wakeWhileDisconnected") }
        set { defaults.set(newValue, forKey: "wakeWhileDisconnected") }
    }

    /// The type-to-Skyglide shortcut. Carbon modifier mask + virtual key code + label.
    static var hotKey: (code: Int, modifiers: Int, label: String) {
        get {
            let label = String((defaults.string(forKey: "hotKeyLabel")
                ?? "option shift space").prefix(80))
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
            // Clamped: a corrupt defaults value trapped UInt32(code)
            // at hot-key registration, on every launch.
            let code = min(127, max(0,
                defaults.object(forKey: "hotKeyCode") as? Int ?? 49))
            let modifiers = min(0xFFFF, max(0,
                defaults.object(forKey: "hotKeyModifiers") as? Int ?? 2560))
            return (code, modifiers, label)
        }
        set {
            defaults.set(min(127, max(0, newValue.code)),
                         forKey: "hotKeyCode")
            defaults.set(min(0xFFFF, max(0, newValue.modifiers)),
                         forKey: "hotKeyModifiers")
            defaults.set(String(newValue.label.prefix(80)),
                         forKey: "hotKeyLabel")
            NotificationCenter.default.post(name: .hotKeyChanged, object: nil)
        }
    }

    // MARK: API key

    private static let keyQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.krishbuilds01.skyglide",
        kSecAttrAccount as String: "gemini-api-key",
    ]

    /// Cached so a rebuilt (re-signed) app asks for Keychain access at most once per launch.
    private static var cachedKey: String?

    static var apiKey: String? {
        if let cachedKey { return cachedKey }
        var query = keyQuery
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let raw = String(data: data, encoding: .utf8)
        else { return nil }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // A key with internal whitespace/newlines breaks the
        // x-goog-api-key header (and the ?key= URL) downstream.
        guard !key.isEmpty, key.count <= 200,
              !key.contains(where: { $0.isWhitespace }) else { return nil }
        cachedKey = key
        return key
    }

    static func saveAPIKey(_ key: String) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.count <= 200,
              !key.contains(where: { $0.isWhitespace }) else { return false }
        // Update in place, add only when absent: delete-then-add lost
        // the old key for good when the add failed.
        let update = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(keyQuery as CFDictionary,
                                   update as CFDictionary)
        if status == errSecItemNotFound {
            var item = keyQuery
            item[kSecValueData as String] = Data(key.utf8)
            item[kSecAttrAccessible as String] =
                kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { return false }
        cachedKey = key
        return true
    }
}


extension Notification.Name { static let hotKeyChanged = Notification.Name("hotKeyChanged") }
