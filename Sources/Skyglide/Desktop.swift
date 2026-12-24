import AppKit

/// Whether the desktop is on screen, and which apps are in front of it.
enum Desktop {
    static var finder: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
    }

    private struct Window {
        let number: Int, layer: Int, pid: pid_t, bounds: CGRect, alpha: Double
    }

    private static func windows() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int, let layer = info[kCGWindowLayer as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, let box = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: box) else { return nil }
            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1
            guard bounds.origin.x.isFinite, bounds.origin.y.isFinite,
                  bounds.width.isFinite, bounds.height.isFinite,
                  bounds.width > 0, bounds.height > 0,
                  alpha.isFinite, alpha >= 0, alpha <= 1
            else { return nil }
            return Window(number: number, layer: layer, pid: pid, bounds: bounds, alpha: alpha)
        }
    }

    /// Finder's icon layer is on screen in every Space but the ones of full screen apps.
    static func isShowing(on display: CGRect) -> Bool {
        isShowing(windows(), on: display)
    }

    private static func isShowing(_ list: [Window], on display: CGRect) -> Bool {
        guard display.origin.x.isFinite, display.origin.y.isFinite,
              display.width.isFinite, display.height.isFinite,
              display.width > 0, display.height > 0,
              let finder = finder?.processIdentifier else { return false }
        let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        // An invisible (alpha 0) icon layer is not a showing desktop.
        return list.contains { $0.pid == finder && $0.layer == iconLevel
            && $0.alpha > 0.01 && $0.bounds.intersects(display) }
    }

    /// Apps with a window over this display, not counting slivers and invisible ones.
    /// Front-to-back window order, deduped: a Set made the order random.
    static func appsInFront(on display: CGRect) -> [NSRunningApplication] {
        appsInFront(windows(), on: display)
    }

    private static func appsInFront(_ list: [Window], on display: CGRect) -> [NSRunningApplication] {
        guard display.origin.x.isFinite, display.origin.y.isFinite,
              display.width.isFinite, display.height.isFinite,
              display.width > 0, display.height > 0 else { return [] }
        var seen: Set<pid_t> = []
        var apps: [NSRunningApplication] = []
        for window in list {
            let visible = window.bounds.intersection(display)
            guard window.layer == 0, window.alpha > 0.01, window.pid != getpid(),
                  visible.width > 60, visible.height > 60,
                  seen.insert(window.pid).inserted,
                  let app = NSRunningApplication(processIdentifier: window.pid)
            else { continue }
            apps.append(app)
        }
        return apps
    }

    /// One window enumeration, not two (isClear ran both helpers).
    static func isClear(on display: CGRect) -> Bool {
        let list = windows()
        return appsInFront(list, on: display).isEmpty && isShowing(list, on: display)
    }

    /// Differs between Spaces, so it tells when one has changed.
    static func windowNumbers() -> Set<Int> { Set(windows().filter { $0.layer <= 0 }.map(\.number)) }
}
