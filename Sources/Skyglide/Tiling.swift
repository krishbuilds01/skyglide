import AppKit

/// Window tiling: split the screen into halves or quadrants and put real app
/// windows into them, through Accessibility. This is what "split Chrome into
/// 4 — top left, top right, bottom left, bottom right" needs; without it the
/// model can only drag corners and gives up.
enum Tiling {
    static func tile(layout: String, app name: String?) -> String {
        let target = name.flatMap { wanted in
            NSWorkspace.shared.runningApplications.first {
                let appName = $0.localizedName ?? ""
                return appName.localizedCaseInsensitiveContains(wanted)
                    || wanted.localizedCaseInsensitiveContains(appName)
            }
        } ?? NSWorkspace.shared.frontmostApplication
        guard let target else { return "error: no app found to tile" }
        let axApp = AXUIElementCreateApplication(target.processIdentifier)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value)
        guard let windows = value as? [AXUIElement], !windows.isEmpty else {
            return "error: \(target.localizedName ?? "that app") has no windows to tile"
        }
        guard let screen = NSScreen.main else { return "error: no screen" }
        // Accessibility coordinates start at the top left of the main screen;
        // visibleFrame is Cocoa coordinates from the bottom left.
        let visible = screen.visibleFrame
        let area = CGRect(x: visible.minX, y: screen.frame.maxY - visible.maxY,
                          width: visible.width, height: visible.height)
        // "top left" / "top-left" like Linux/Windows tile_windows.
        let regions = regions(for: layout.lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_"), in: area)
        guard !regions.isEmpty else {
            return "error: unknown layout \"\(layout)\" — use quadrants, halves, left, right, top, bottom, top_left, top_right, bottom_left or bottom_right"
        }
        let count = min(windows.count, regions.count)
        for i in 0..<count {
            place(windows[i], in: regions[i])
            AXUIElementPerformAction(windows[i], kAXRaiseAction as CFString)
        }
        let appName = target.localizedName ?? "app"
        if count < regions.count {
            return "partial: tiled \(count) \(appName) window(s) into \(layout); \(regions.count - count) more window(s) needed — open them (e.g. cmd+n, or copy a tab's address into a new window) and tile again"
        }
        return "tiled \(count) \(appName) window(s): \(layout)"
    }

    private static func place(_ window: AXUIElement, in rect: CGRect) {
        var size = rect.size
        var origin = rect.origin
        // Size, position, size again: apps clamp size to where the window sits.
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
        if let value = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        }
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
    }

    private static func regions(for layout: String, in area: CGRect) -> [CGRect] {
        let w = area.width / 2, h = area.height / 2
        let tl = CGRect(x: area.minX, y: area.minY, width: w, height: h)
        let tr = CGRect(x: area.minX + w, y: area.minY, width: w, height: h)
        let bl = CGRect(x: area.minX, y: area.minY + h, width: w, height: h)
        let br = CGRect(x: area.minX + w, y: area.minY + h, width: w, height: h)
        switch layout {
        case "quadrants", "quarters", "grid", "2x2": return [tl, tr, bl, br]
        case "halves", "split": return [CGRect(x: area.minX, y: area.minY, width: w, height: area.height),
                                        CGRect(x: area.minX + w, y: area.minY, width: w, height: area.height)]
        // "topleft" / "left half" like Linux/Windows tile_windows.
        case "left", "left_half", "half_left": return [CGRect(x: area.minX, y: area.minY, width: w, height: area.height)]
        case "right", "right_half", "half_right": return [CGRect(x: area.minX + w, y: area.minY, width: w, height: area.height)]
        case "top", "top_half", "half_top": return [CGRect(x: area.minX, y: area.minY, width: area.width, height: h)]
        case "bottom", "bottom_half", "half_bottom": return [CGRect(x: area.minX, y: area.minY + h, width: area.width, height: h)]
        case "top_left", "topleft": return [tl]
        case "top_right", "topright": return [tr]
        case "bottom_left", "bottomleft": return [bl]
        case "bottom_right", "bottomright": return [br]
        case "full", "maximize", "maximise", "maximized", "fullscreen", "full_screen": return [area]
        default: return []
        }
    }
}
