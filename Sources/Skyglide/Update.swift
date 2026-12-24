import Foundation

/// Checks GitHub once per launch so nobody stays on an old version.
enum Update {
    static var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    private static var cachedTag: String?
    private static var cachedAt = Date.distantPast
    private static var checkedCurrent = false

    /// The newer version's tag (like "v0.7.0"), or nil when current or offline.
    /// Cached 6 h: every panel open paid a HEAD request and re-alerted
    /// "new version" after the user already tapped Later. A failed
    /// check is not cached, so the next open retries. `force` is the
    /// footer's Updates button, pressed on purpose.
    static func newer(force: Bool = false) async -> String? {
        if !force, cachedAt.isFresh(within: 6 * 3600) {
            if let cachedTag { return cachedTag }
            if checkedCurrent { return nil }
        }
        // The releases page redirect, not the API: no rate limit to silently fail on.
        let url = URL(string: "https://github.com/krishbuilds01/skyglide/releases/latest")!
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let tag = response.url?.lastPathComponent, tag.hasPrefix("v"),
              tag.count <= 32 else { return nil }
        cachedAt = Date()
        if isNewer(tag, than: current) {
            cachedTag = tag
            checkedCurrent = false
            return tag
        }
        cachedTag = nil
        checkedCurrent = true
        return nil
    }

    static func isNewer(_ tag: String, than version: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            // Leading v only, numeric head of each part: "v1.8.2-beta"
            // read as 1.8.0 before, so a prerelease never looked newer.
            let trimmed = s.hasPrefix("v") || s.hasPrefix("V") ? String(s.dropFirst()) : s
            // Empty segments kept: "v1..2" read as 1.2 before.
            return trimmed.prefix(64)
                .split(separator: ".", omittingEmptySubsequences: false)
                .prefix(8).map { part in
                // Clamp: a huge digit run overflowed Int and read as 0.
                min(Int(part.prefix { $0.isNumber }.prefix(6)) ?? 0, 999999)
            }
        }
        let (a, b) = (parts(tag), parts(version))
        for i in 0..<max(a.count, b.count) {
            let (x, y) = (i < a.count ? a[i] : 0, i < b.count ? b[i] : 0)
            if x != y { return x > y }
        }
        // Same numbers: the full release beats a running prerelease
        // (1.8.2 over 1.8.2-beta was never offered); a prerelease
        // tag over the same release stays not newer.
        func prerelease(_ s: String) -> Bool {
            let head = s.split(separator: "+", maxSplits: 1).first ?? ""
            return head.contains("-")
        }
        return prerelease(version) && !prerelease(tag)
    }
}

extension Update {
    /// Downloads the latest DMG, swaps the app in place, relaunches. False on any failure.
    /// Progress reports "Downloading… 42%" then "Installing…" for live UI.
    @MainActor static func install(tag knownTag: String? = nil,
                                   progress: @escaping (String) -> Void = { _ in }) async -> Bool {
        // The banner already knows the tag: re-checking could fail
        // offline and refuse an install the user just approved.
        var tag = knownTag
        if tag == nil { tag = await newer() }
        // Tag goes into a download URL: a knownTag with "/" or
        // spaces fetched a different asset (or trapped URL(string:)!).
        guard let tag, tag.count <= 32, tag.hasPrefix("v"),
              tag.dropFirst().allSatisfy({
                  $0.isNumber || $0 == "." || $0 == "-"
                      || $0.isLetter
              }),
              tag.dropFirst().first?.isNumber == true
        else { return false }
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
        // Off the main actor: hdiutil/ditto blocked it for seconds, so
        // "Installing…" never rendered and the panel froze mid-update.
        let ok = await Task.detached { Self.swapIn(downloaded: downloaded, version: version) }.value
        guard ok else { return false }
        AppDelegate.relaunch()
        return true
    }

    /// Mounts the DMG, stages the app, swaps it in. False on any failure,
    /// with the working app left in place. Runs off the main actor.
    private static func swapIn(downloaded: URL, version: String) -> Bool {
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
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return false }
            // A hung hdiutil used to hang the update (and the app) forever.
            let deadline = Date().addingTimeInterval(60)
            while p.isRunning, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if p.isRunning { p.terminate(); return false }
            return p.terminationStatus == 0
        }
        _ = run("/usr/bin/hdiutil", ["detach", mount, "-force"])
        guard run("/usr/bin/hdiutil", ["attach", file.path, "-nobrowse", "-mountpoint", mount]) else { return false }
        defer { _ = run("/usr/bin/hdiutil", ["detach", mount, "-force"]) }
        let target = Bundle.main.bundleURL
        let staged = dir.appendingPathComponent("Skyglide-staged.app")
        guard run("/usr/bin/ditto", ["\(mount)/Skyglide.app", staged.path]) else { return false }
        // The staged app must be the version the tag promised, and
        // Skyglide itself, before the working copy is touched.
        let stagedInfo = Bundle(url: staged)?.infoDictionary
        guard stagedInfo?["CFBundleShortVersionString"] as? String == version,
              stagedInfo?["CFBundleIdentifier"] as? String
                == Bundle.main.infoDictionary?["CFBundleIdentifier"] as? String
        else { return false }
        // Keep the working app until the new one is fully in place: deleting
        // it first meant a failed copy left no Skyglide at all.
        let backup = dir.appendingPathComponent("Skyglide-backup.app")
        guard (try? FileManager.default.moveItem(at: target, to: backup)) != nil else { return false }
        let ok = run("/usr/bin/ditto", [staged.path, target.path])
        if !ok {
            _ = run("/bin/rm", ["-rf", target.path]) // partial copy
            try? FileManager.default.moveItem(at: backup, to: target)
            return false
        }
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
        // Double math: totalBytesWritten * 100 overflowed Int64 on
        // a huge (or lying) Content-Length.
        let percent = min(100, max(0, Int(
            Double(totalBytesWritten) * 100
                / Double(totalBytesExpectedToWrite))))
        guard percent != lastPercent else { return }
        lastPercent = percent
        onPercent(percent)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
