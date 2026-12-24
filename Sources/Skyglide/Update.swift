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
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let tag = response.url?.lastPathComponent, tag.hasPrefix("v") else { return nil }
        return isNewer(tag, than: current) ? tag : nil
    }

    static func isNewer(_ tag: String, than version: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            // Leading v only, numeric head of each part: "v1.8.2-beta"
            // read as 1.8.0 before, so a prerelease never looked newer.
            let trimmed = s.hasPrefix("v") || s.hasPrefix("V") ? String(s.dropFirst()) : s
            // Empty segments kept: "v1..2" read as 1.2 before.
            return trimmed.split(separator: ".", omittingEmptySubsequences: false).map { part in
                Int(part.prefix { $0.isNumber }) ?? 0
            }
        }
        let (a, b) = (parts(tag), parts(version))
        for i in 0..<max(a.count, b.count) {
            let (x, y) = (i < a.count ? a[i] : 0, i < b.count ? b[i] : 0)
            if x != y { return x > y }
        }
        // Same numbers: a prerelease of the running version is not newer.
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
        defer { session.finishTasksAndInvalidate() }
        guard let (downloaded, response) = try? await session.download(from: link),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        progress("Installing…")
        // A fresh private folder, not predictable /tmp names another local
        // process could pre-plant as a symlink.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyglide-update-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil
        else { return false }
        defer { try? FileManager.default.removeItem(at: dir) }
        // hdiutil refuses files without a .dmg extension; the download temp file has none.
        let file = dir.appendingPathComponent("Skyglide-update.dmg")
        guard (try? FileManager.default.moveItem(at: downloaded, to: file)) != nil else { return false }
        let mount = dir.appendingPathComponent("mnt").path
        try? FileManager.default.createDirectory(atPath: mount, withIntermediateDirectories: true)
        func run(_ path: String, _ args: [String]) -> Bool {
            let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
            return (try? p.run()) != nil && { p.waitUntilExit(); return p.terminationStatus == 0 }()
        }
        _ = run("/usr/bin/hdiutil", ["detach", mount, "-force"])
        guard run("/usr/bin/hdiutil", ["attach", file.path, "-nobrowse", "-mountpoint", mount]) else { return false }
        defer { _ = run("/usr/bin/hdiutil", ["detach", mount, "-force"]) }
        let target = Bundle.main.bundleURL
        let staged = dir.appendingPathComponent("Skyglide-staged.app").path
        guard run("/usr/bin/ditto", ["\(mount)/Skyglide.app", staged]) else { return false }
        // Keep the working app until the new one is fully in place: deleting
        // it first meant a failed copy left no Skyglide at all.
        let backup = dir.appendingPathComponent("Skyglide-backup.app")
        guard (try? FileManager.default.moveItem(at: target, to: backup)) != nil else { return false }
        let ok = run("/usr/bin/ditto", [staged, target.path])
        if !ok {
            _ = run("/bin/rm", ["-rf", target.path]) // partial copy
            try? FileManager.default.moveItem(at: backup, to: target)
            return false
        }
        AppDelegate.relaunch()
        return true
    }
}


/// Reports download percentage for the update UI.
final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
    let onPercent: (Int) -> Void
    private var lastPercent = -1
    init(_ onPercent: @escaping (Int) -> Void) { self.onPercent = onPercent }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let percent = Int(totalBytesWritten * 100 / totalBytesExpectedToWrite)
        guard percent != lastPercent else { return }
        lastPercent = percent
        onPercent(percent)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
