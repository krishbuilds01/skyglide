import Foundation

/// Checks GitHub once per launch so nobody stays on an old version.
enum Update {
    static var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// The newer version's tag (like "v0.7.0"), or nil when current or offline.
    static func newer() async -> String? {
        // The releases page redirect, not the API: no rate limit to silently fail on.
        let url = URL(string: "https://github.com/krishbuilds01/skyglide/releases/latest")!
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let tag = response.url?.lastPathComponent, tag.hasPrefix("v") else { return nil }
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

extension Update {
    /// Downloads the latest DMG, swaps the app in place, relaunches. False on any failure.
    /// Progress reports "Downloading… 42%" then "Installing…" for live UI.
    @MainActor static func install(progress: @escaping (String) -> Void = { _ in }) async -> Bool {
        guard let tag = await newer() else { return false }
        let version = String(tag.dropFirst())
        // Releases carry one DMG per chip; download the one for this Mac.
        #if arch(arm64)
        let suffix = "-macOS-Apple-Silicon"
        #else
        let suffix = "-macOS-Intel"
        #endif
        let link = URL(string: "https://github.com/krishbuilds01/skyglide/releases/download/\(tag)/Skyglide-\(version)\(suffix).dmg")!
        progress("Downloading… 0%")
        let delegate = DownloadProgress { pct in Task { @MainActor in progress("Downloading… \(pct)%") } }
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        guard let (downloaded, response) = try? await session.download(from: link),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        progress("Installing…")
        // hdiutil refuses files without a .dmg extension; the download temp file has none.
        let file = URL(fileURLWithPath: "/tmp/Skyglide-update.dmg")
        try? FileManager.default.removeItem(at: file)
        guard (try? FileManager.default.moveItem(at: downloaded, to: file)) != nil else { return false }
        let mount = "/tmp/skyglide-update"
        func run(_ path: String, _ args: [String]) -> Bool {
            let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
            return (try? p.run()) != nil && { p.waitUntilExit(); return p.terminationStatus == 0 }()
        }
        _ = run("/usr/bin/hdiutil", ["detach", mount, "-force"])
        guard run("/usr/bin/hdiutil", ["attach", file.path, "-nobrowse", "-mountpoint", mount]) else { return false }
        defer { _ = run("/usr/bin/hdiutil", ["detach", mount, "-force"]) }
        let target = Bundle.main.bundleURL
        let staged = "/tmp/Skyglide-staged.app"
        _ = run("/bin/rm", ["-rf", staged])
        guard run("/usr/bin/ditto", ["\(mount)/Skyglide.app", staged]) else { return false }
        let ok = run("/bin/rm", ["-rf", target.path])
            && run("/usr/bin/ditto", [staged, target.path])
        if ok { AppDelegate.relaunch() }
        return ok
    }
}


/// Reports download percentage for the update UI.
final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
    let onPercent: (Int) -> Void
    init(_ onPercent: @escaping (Int) -> Void) { self.onPercent = onPercent }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onPercent(Int(totalBytesWritten * 100 / totalBytesExpectedToWrite))
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
