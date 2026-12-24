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
              tag.count <= 32 else {
            // A forced check offline must not un-know a newer
            // version the banner already offered.
            return cachedTag
        }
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
        // Core numbers, then prerelease identifiers (semver order).
        // Splitting the whole string on "." made "1.8.2-beta.1" read
        // as core 1.8.2.1: a beta.1 tag looked newer than the 1.8.2
        // release, and the release was never offered over beta.1.
        func split(_ s: String) -> (core: [Int], pre: [String]) {
            let trimmed = s.hasPrefix("v") || s.hasPrefix("V")
                ? String(s.dropFirst()) : s
            let noBuild = trimmed.split(separator: "+", maxSplits: 1)
                .first.map(String.init) ?? trimmed
            let halves = noBuild.split(separator: "-", maxSplits: 1,
                                       omittingEmptySubsequences: false)
            // Empty segments kept: "v1..2" read as 1.2 before.
            let core = (halves.first ?? "").prefix(64)
                .split(separator: ".", omittingEmptySubsequences: false)
                .prefix(8).map { part in
                    // Clamp: a huge digit run overflowed Int and read as 0.
                    min(Int(part.prefix { $0.isNumber }.prefix(6)) ?? 0,
                        999999)
                }
            let pre = halves.count > 1
                ? halves[1].prefix(64)
                    .split(separator: ".", omittingEmptySubsequences: false)
                    .prefix(8).map { String($0.prefix(16)) }
                : []
            return (Array(core), Array(pre))
        }
        let (a, b) = (split(tag), split(version))
        for i in 0..<max(a.core.count, b.core.count) {
            let (x, y) = (i < a.core.count ? a.core[i] : 0,
                          i < b.core.count ? b.core[i] : 0)
            if x != y { return x > y }
        }
        // Same core: the full release beats a prerelease; between
        // prereleases, identifiers compare in order (beta.2 over
        // beta.1, beta over alpha, a longer tail over its prefix).
        if a.pre.isEmpty || b.pre.isEmpty {
            return a.pre.isEmpty && !b.pre.isEmpty
        }
        for i in 0..<max(a.pre.count, b.pre.count) {
            if i >= a.pre.count { return false }
            if i >= b.pre.count { return true }
            let (x, y) = (a.pre[i], b.pre[i])
            if x == y { continue }
            let xNum = !x.isEmpty && x.allSatisfy({ $0.isNumber })
            let yNum = !y.isEmpty && y.allSatisfy({ $0.isNumber })
            if xNum, yNum {
                // By value without Int overflow on a long digit run.
                let (xs, ys) = (x.drop(while: { $0 == "0" }),
                                y.drop(while: { $0 == "0" }))
                if xs.count != ys.count { return xs.count > ys.count }
                // Equal value, different zeros ("beta.01.2" vs
                // "beta.1.1"): the next identifier decides.
                if xs != ys { return xs > ys }
                continue
            }
            // Numeric identifiers rank below alphanumeric ones.
            if xNum { return false }
            if yNum { return true }
            return x > y
        }
        return false
    }

    /// A tag that can go into a download URL and name a real asset:
    /// "v1..2" / "v1.2-" passed the old character check and 404ed.
    static func isValidTag(_ tag: String) -> Bool {
        guard tag.count <= 32, tag.hasPrefix("v"),
              tag.dropFirst().first?.isNumber == true,
              !tag.contains(".."), !tag.hasSuffix("."),
              !tag.hasSuffix("-"),
              tag.dropFirst().allSatisfy({
                  $0.isNumber || $0 == "." || $0 == "-" || $0.isLetter
              })
        else { return false }
        return true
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
        guard let tag, isValidTag(tag) else { return false }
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
        // A tampered/corrupt bundle with the right plist swapped in
        // unchecked; the signature must verify before the working
        // copy is touched.
        guard run("/usr/bin/codesign",
                  ["--verify", "--deep", "--strict", staged.path])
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
