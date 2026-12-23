import Foundation

/// Checks GitHub once per launch so nobody stays on an old version.
enum Update {
    static var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// The newer version's tag (like "v0.7.0"), or nil when current or offline.
    static func newer() async -> String? {
        let url = URL(string: "https://api.github.com/repos/krishbuilds01/skyglide/releases/latest")!
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else { return nil }
        return isNewer(tag, than: current) ? tag : nil
    }

    static func isNewer(_ tag: String, than version: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .split(separator: ".").map { Int($0) ?? 0 }
        }
        let (a, b) = (parts(tag), parts(version))
        for i in 0..<max(a.count, b.count) {
            let (x, y) = (i < a.count ? a[i] : 0, i < b.count ? b[i] : 0)
            if x != y { return x > y }
        }
        return false
    }
}
