import Foundation

/// Opt-in anonymous usage counter; mirrors shared/counter.js on Linux/Windows.
/// Off by default. Nothing is sent unless the user turns on "Share anonymous
/// usage stats" AND an endpoint is configured below. The payload is exactly
/// {install_id, platform, arch, app_version, os_version}: a random ID created
/// only when the toggle is turned on and deleted when it is turned off. The
/// server derives the country from the request IP and never stores the IP.
/// No name, email, API key, screen, voice, location or serials — ever.
/// Set `endpoint` to the deployed docs/counter/ Worker URL to enable pings;
/// while it is empty the app never pings, toggle or not. The
/// SKYGLIDE_COUNTER_URL env var overrides it (self-hosting, tests).
enum Counter {
    static let endpoint = ""
    /// Shown verbatim under the toggle on every platform. Keep it exact.
    static let detail = "Once a day: random install ID, platform, arch, app version, "
        + "OS version. Country from IP; IP not stored."

    private static let defaults = UserDefaults.standard
    private static var started = false
    private static var pinging = false
    private static var timer: Timer?

    static var enabled: Bool { defaults.bool(forKey: "shareAnonymousStats") }

    /// Turning on creates the random ID (only then); turning off deletes it
    /// and the last-ping mark, so a later turn-on is a brand-new install.
    static func setEnabled(_ on: Bool) {
        defaults.set(on, forKey: "shareAnonymousStats")
        if on {
            if defaults.string(forKey: "counterInstallID") == nil {
                defaults.set(UUID().uuidString.lowercased(), forKey: "counterInstallID")
            }
            Task { await maybePing() }
        } else {
            defaults.removeObject(forKey: "counterInstallID")
            defaults.removeObject(forKey: "counterLastPing")
        }
    }

    /// Check on launch, then every 6 hours; the due-check inside keeps it
    /// to at most one ping a day, and a no-op while off or unconfigured.
    static func start() {
        guard !started else { return }
        started = true
        Task { await maybePing() }
        DispatchQueue.main.async {
            timer = Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { _ in
                Task { await maybePing() }
            }
        }
    }

    /// The exact body that goes on the wire. Nothing else.
    static func payload(installID: String) -> [String: String] {
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x64"
        #endif
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return [
            "install_id": installID,
            "platform": "macos",
            "arch": arch,
            "app_version": Update.current,
            "os_version": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
        ]
    }

    static func isDue(lastPing: Double, now: Date = Date()) -> Bool {
        // NaN or far-future last-ping (clock set ahead, then fixed)
        // meant never due again.
        guard lastPing.isFinite else { return true }
        let age = now.timeIntervalSince1970 - lastPing
        return age >= 24 * 60 * 60 || age < -24 * 60 * 60
    }

    /// https only, so the ID never travels in clear text. Plain http is
    /// allowed for a loopback mock in tests and nowhere else.
    static func validEndpoint(_ raw: String) -> URL? {
        // Pasted endpoints arrive with spaces; scheme/host case is
        // not significant ("HTTPS://LOCALHOST" was refused).
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 2048, let url = URL(string: trimmed),
              let host = url.host?.lowercased(),
              url.user == nil, url.password == nil
        else { return nil }
        if url.scheme?.lowercased() == "https" { return url }
        if url.scheme?.lowercased() == "http",
           host == "127.0.0.1" || host == "localhost" || host == "::1" { return url }
        return nil
    }

    static func maybePing() async {
        // Launch check + toggle-on raced: both pinged the same day.
        guard !pinging else { return }
        pinging = true
        defer { pinging = false }
        // A corrupt/tampered stored ID went on the wire whole; only
        // the UUID we minted may ever be sent.
        if enabled, let stored = defaults.string(forKey: "counterInstallID"),
           UUID(uuidString: stored) == nil {
            defaults.set(UUID().uuidString.lowercased(), forKey: "counterInstallID")
        }
        guard enabled, let installID = defaults.string(forKey: "counterInstallID"),
              let url = validEndpoint(
                ProcessInfo.processInfo.environment["SKYGLIDE_COUNTER_URL"] ?? endpoint),
              isDue(lastPing: defaults.double(forKey: "counterLastPing"))
        else { return }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Explicit, so URLSession's default agent string cannot add OS
        // details beyond the payload above.
        request.setValue("Skyglide/\(Update.current)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(
            withJSONObject: payload(installID: installID), options: [.sortedKeys])
        // Status only: data(for:) downloaded whatever body the
        // endpoint chose to send, unbounded.
        guard let (bytes, response) = try? await URLSession.shared.bytes(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
        else { return } // last-ping only moves on success; retry next check
        _ = bytes
        defaults.set(Date().timeIntervalSince1970, forKey: "counterLastPing")
    }
}
