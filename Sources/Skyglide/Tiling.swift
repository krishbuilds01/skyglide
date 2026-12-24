import AppKit

/// Window tiling: split the screen into halves or quadrants and put real app
/// windows into them, through Accessibility. This is what "split Chrome into
/// 4 — top left, top right, bottom left, bottom right" needs; without it the
/// model can only drag corners and gives up.
enum Tiling {
    static func tile(layout: String, app name: String?) -> String {
        // Exact, then prefix, then contains. An empty name matched the
        // first running app (contains "" is true) and tiled that instead.
        let wanted = String((name ?? "").prefix(200))
            .trimmingCharacters(in: .whitespaces)
        let wantedLower = wanted.lowercased()
        let running = NSWorkspace.shared.runningApplications
        let target = wanted.isEmpty ? NSWorkspace.shared.frontmostApplication
            : running.first { ($0.localizedName ?? "").localizedCaseInsensitiveCompare(wanted) == .orderedSame }
            ?? running.first { ($0.localizedName ?? "").lowercased().hasPrefix(wantedLower) }
            ?? running.first {
                let appName = $0.localizedName ?? ""
                return !appName.isEmpty
                    && (appName.localizedCaseInsensitiveContains(wanted)
                        || wanted.localizedCaseInsensitiveContains(appName))
            }
        guard let target else { return "error: no app found to tile" }
        let axApp = AXUIElementCreateApplication(target.processIdentifier)
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value)
        // Minimized windows ignore position/size; tiling one reported
        // success while nothing moved.
        let windows = (value as? [AXUIElement] ?? []).filter { window in
            var minimized: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized)
            return (minimized as? Bool) != true
        }
        guard !windows.isEmpty else {
            return "error: \(target.localizedName ?? "that app") has no windows to tile"
        }
        guard let screen = NSScreen.main else { return "error: no screen" }
        // Accessibility coordinates start at the top left of the main screen;
        // visibleFrame is Cocoa coordinates from the bottom left.
        let visible = screen.visibleFrame
        let area = CGRect(x: visible.minX, y: screen.frame.maxY - visible.maxY,
                          width: visible.width, height: visible.height)
        // "top left" / "top-left" like Linux/Windows tile_windows.
        let regions = regions(for: layout.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_"), in: area)
        guard !regions.isEmpty else {
            return "error: unknown layout \"\(Files.flat(layout))\" — use quadrants, halves, thirds, left, right, top, bottom, corners, left_third, center_third or right_third"
        }
        let count = min(windows.count, regions.count)
        var placed = 0
        for i in 0..<count {
            if place(windows[i], in: regions[i]) { placed += 1 }
            AXUIElementPerformAction(windows[i], kAXRaiseAction as CFString)
        }
        // AX refused every move (no permission, full-screen window)
        // and tile() still reported "tiled".
        guard placed > 0 else {
            return "error: could not move \(target.localizedName ?? "that app") windows — check Accessibility permission, and that the window is not full screen"
        }
        let appName = target.localizedName ?? "app"
        if count < regions.count {
            return "partial: tiled \(count) \(appName) window(s) into \(Files.flat(layout)); \(regions.count - count) more window(s) needed — open them (e.g. cmd+n, or copy a tab's address into a new window) and tile again"
        }
        return "tiled \(count) \(appName) window(s): \(Files.flat(layout))"
    }

    @discardableResult
    private static func place(_ window: AXUIElement, in rect: CGRect) -> Bool {
        var size = rect.size
        var origin = rect.origin
        var moved = false
        // Size, position, size again: apps clamp size to where the window sits.
        if let value = AXValueCreate(.cgSize, &size) {
            moved = AXUIElementSetAttributeValue(
                window, kAXSizeAttribute as CFString, value) == .success
                || moved
        }
        if let value = AXValueCreate(.cgPoint, &origin) {
            moved = AXUIElementSetAttributeValue(
                window, kAXPositionAttribute as CFString, value) == .success
                || moved
        }
        if let value = AXValueCreate(.cgSize, &size) {
            moved = AXUIElementSetAttributeValue(
                window, kAXSizeAttribute as CFString, value) == .success
                || moved
        }
        return moved
    }

    static func regions(for layoutIn: String, in area: CGRect) -> [CGRect] {
        // NaN/negative area produced NaN rects AX silently ignored
        // while tile() reported success.
        guard area.origin.x.isFinite, area.origin.y.isFinite,
              area.width.isFinite, area.height.isFinite,
              area.width > 0, area.height > 0 else { return [] }
        // "left half of screen" / "top-left corner" (JS parity).
        // Normalised here, not only in tile(): "Top  Left" with a
        // double space or a tab was an unknown layout.
        var layout = String(layoutIn.prefix(100)).lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == "_" || $0 == "-" })
            .joined(separator: "_")
        // Repeatedly: "top_left_corner_of_screen" carries two tails
        // and was an unknown layout after stripping only one.
        var stripped = true
        while stripped {
            stripped = false
            for tail in ["_of_the_screen", "_of_screen", "_of_the_window",
                         "_of_window", "_screen", "_window", "_corners", "_corner"]
            where layout.hasSuffix(tail) && layout.count > tail.count {
                layout = String(layout.dropLast(tail.count))
                stripped = true
                break
            }
        }
        // "left 40%" / "right 60 percent" / "left 1/4" / "left quarter"
        // ultrawide split (JS parity).
        let baseLayout = ["left_quarter": "left_1/4",
                           "right_quarter": "right_1/4",
                           "top_quarter": "top_1/4",
                           "bottom_quarter": "bottom_1/4",
                           "left_three_quarters": "left_3/4",
                           "right_three_quarters": "right_3/4",
                           "top_three_quarters": "top_3/4",
                           "bottom_three_quarters": "bottom_3/4"][layout] ?? layout
        // "50% left" is the same split said percent-first (JS parity).
        let shareLayout = { () -> String in
            let bits = baseLayout.split(separator: "_").map(String.init)
            if bits.count == 2, ["left", "right", "top", "bottom"].contains(bits[1]),
               bits[0].hasSuffix("%") || bits[0].allSatisfy({ $0.isNumber }) {
                return bits[1] + "_" + bits[0]
            }
            if bits.count == 2,
               ["left", "right", "top", "bottom"].contains(bits[1]),
               bits[0].contains("/") {
                return bits[1] + "_" + bits[0] // "3/4 left" fraction-first
            }
            if bits.count == 3, bits[1] == "percent",
               ["left", "right", "top", "bottom"].contains(bits[2]) {
                return bits[2] + "_" + bits[0] + "_percent"
            }
            return baseLayout
        }()
        for side in ["left", "right", "top", "bottom", "center", "centre", "middle"]
        where shareLayout.hasPrefix(side + "_") {
            let rest = String(shareLayout.dropFirst(side.count + 1))
            var share: CGFloat? = nil
            if rest.hasSuffix("%"), let n = Double(rest.dropLast()) {
                share = CGFloat(n / 100)
            } else if rest.hasSuffix("percent"),
                      let n = Double(rest.dropLast(7).trimmingCharacters(
                          in: CharacterSet(charactersIn: "_"))) {
                share = CGFloat(n / 100)
            } else {
                let bits = rest.split(separator: "/")
                if bits.count == 2, let n = Double(bits[0]),
                   let d = Double(bits[1]), d > 0 {
                    share = CGFloat(n / d)
                }
            }
            if let share {
                // 100% is the whole side, not an unknown layout.
                guard share > 0, share <= 1 else { return [] }
                // A tiny area rounded the share to a 0-size rect AX
                // silently ignored while tile() reported success.
                let sw = min(area.width,
                             max(1, (area.width * share).rounded(.down)))
                let sh = min(area.height,
                             max(1, (area.height * share).rounded(.down)))
                switch side {
                case "center", "centre", "middle":
                    return [CGRect(x: area.minX + (area.width - sw) / 2,
                                   y: area.minY + (area.height - sh) / 2,
                                   width: sw, height: sh)]
                case "left":
                    return [CGRect(x: area.minX, y: area.minY,
                                   width: sw, height: area.height)]
                case "right":
                    return [CGRect(x: area.minX + area.width - sw,
                                   y: area.minY, width: sw,
                                   height: area.height)]
                case "top":
                    return [CGRect(x: area.minX, y: area.minY,
                                   width: area.width, height: sh)]
                default:
                    return [CGRect(x: area.minX,
                                   y: area.minY + area.height - sh,
                                   width: area.width, height: sh)]
                }
            }
        }
        let w = area.width / 2, h = area.height / 2
        let tl = CGRect(x: area.minX, y: area.minY, width: w, height: h)
        let tr = CGRect(x: area.minX + w, y: area.minY, width: w, height: h)
        let bl = CGRect(x: area.minX, y: area.minY + h, width: w, height: h)
        let br = CGRect(x: area.minX + w, y: area.minY + h, width: w, height: h)
        switch layout {
        // "corners" is what tile()'s own error message promises.
        case "quadrants", "quarters", "grid", "2x2", "grid_2x2",
             "corners", "four_corners": return [tl, tr, bl, br]
        case "halves", "split", "side_by_side", "2_columns",
             "two_columns", "vertical_halves", "vertical_split",
             "split_vertically", "left_and_right": return [CGRect(x: area.minX, y: area.minY, width: w, height: area.height),
                                        CGRect(x: area.minX + w, y: area.minY, width: w, height: area.height)]
        // "topleft" / "left half" like Linux/Windows tile_windows.
        case "left", "left_half", "half_left", "west", "left_side",
             "left_column", "split_screen_left", "half_screen_left",
             "left_edge", "full_height_left": return [CGRect(x: area.minX, y: area.minY, width: w, height: area.height)]
        case "right", "right_half", "half_right", "east", "right_side",
             "right_column", "split_screen_right", "half_screen_right",
             "right_edge", "full_height_right": return [CGRect(x: area.minX + w, y: area.minY, width: w, height: area.height)]
        case "top", "top_half", "half_top", "north", "upper", "top_side",
             "upper_half", "top_edge", "full_width_top": return [CGRect(x: area.minX, y: area.minY, width: area.width, height: h)]
        case "bottom", "bottom_half", "half_bottom", "south", "lower",
             "bottom_side", "lower_half", "bottom_edge",
             "full_width_bottom": return [CGRect(x: area.minX, y: area.minY + h, width: area.width, height: h)]
        case "top_left", "topleft", "nw", "north_west", "northwest",
             "quarter_screen_top_left": return [tl]
        case "top_right", "topright", "ne", "north_east", "northeast",
             "quarter_screen_top_right": return [tr]
        case "bottom_left", "bottomleft", "sw", "south_west", "southwest",
             "quarter_screen_bottom_left": return [bl]
        case "bottom_right", "bottomright", "se", "south_east", "southeast",
             "quarter_screen_bottom_right": return [br]
        case "rows", "2_rows", "two_rows", "stacked", "horizontal_halves",
             "horizontal_split", "split_horizontally", "top_and_bottom":
            return [CGRect(x: area.minX, y: area.minY, width: area.width, height: h),
                    CGRect(x: area.minX, y: area.minY + h, width: area.width,
                           height: area.height - h)]
        case "top_center", "top_centre", "top_middle":
            return [CGRect(x: area.minX + w / 2, y: area.minY, width: w, height: h)]
        case "bottom_center", "bottom_centre", "bottom_middle":
            return [CGRect(x: area.minX + w / 2, y: area.minY + h,
                           width: w, height: area.height - h)]
        case "left_center", "left_centre", "left_middle":
            return [CGRect(x: area.minX, y: area.minY + h / 2, width: w, height: h)]
        case "right_center", "right_centre", "right_middle":
            return [CGRect(x: area.minX + w, y: area.minY + h / 2,
                           width: area.width - w, height: h)]
        case "thirds", "3_columns", "three_columns", "left_third", "third_left", "center_third",
             "centre_third", "third_center", "right_third", "third_right",
             "left_two_thirds", "two_thirds_left",
             "right_two_thirds", "two_thirds_right",
             "first_third", "second_third", "third_third", "last_third",
             "left_one_third", "right_one_third", "center_one_third",
             "centre_one_third", "leftmost_third", "rightmost_third",
             "first_column", "second_column", "third_column",
             "main_left", "main_right", "big_left", "big_right",
             "small_left", "small_right", "columns",
             // "left 2/3" / "right 1/3" is how people write the thirds.
             "left_2/3", "right_2/3", "left_1/3", "center_1/3",
             "centre_1/3", "right_1/3":
            let tw = area.width / 3
            let third = { (i: CGFloat, n: CGFloat) in
                CGRect(x: area.minX + tw * i, y: area.minY,
                       width: tw * n, height: area.height) }
            switch layout {
            case "thirds", "3_columns", "three_columns", "columns":
                return [third(0, 1), third(1, 1),
                CGRect(x: area.minX + 2 * tw, y: area.minY,
                       width: area.width - 2 * tw, height: area.height)]
            case "left_third", "third_left", "left_1/3",
                 "first_third", "left_one_third", "leftmost_third",
                 "first_column", "small_left": return [third(0, 1)]
            case "center_third", "centre_third", "third_center",
                 "center_1/3", "centre_1/3", "second_third",
                 "center_one_third", "centre_one_third",
                 "second_column":
                return [third(1, 1)]
            case "right_third", "third_right", "right_1/3",
                 "third_third", "last_third", "right_one_third",
                 "rightmost_third", "third_column", "small_right":
                return [CGRect(x: area.minX + 2 * tw, y: area.minY,
                               width: area.width - 2 * tw, height: area.height)]
            case "left_two_thirds", "two_thirds_left", "left_2/3",
                 "main_left", "big_left":
                return [third(0, 2)]
            default:
                return [CGRect(x: area.minX + tw, y: area.minY,
                               width: area.width - tw, height: area.height)]
            }
        case "top_third", "middle_third", "bottom_third",
             "top_1/3", "bottom_1/3", "upper_third", "lower_third",
             "middle_row", "center_row", "centre_row", "first_row",
             "second_row", "third_row":
            let th = area.height / 3
            let i: CGFloat = ["top_third", "top_1/3", "upper_third",
                              "first_row"].contains(layout) ? 0
                : ["middle_third", "middle_row", "center_row",
                   "centre_row", "second_row"].contains(layout) ? 1 : 2
            return [CGRect(x: area.minX, y: area.minY + th * i,
                           width: area.width,
                           height: i == 2 ? area.height - 2 * th : th)]
        case "top_two_thirds", "top_2/3":
            return [CGRect(x: area.minX, y: area.minY, width: area.width,
                           height: area.height / 3 * 2)]
        case "bottom_two_thirds", "bottom_2/3":
            let th = area.height / 3
            return [CGRect(x: area.minX, y: area.minY + th,
                           width: area.width, height: area.height - th)]
        // "put it in the center": centered half-size window.
        case "center", "centre", "middle", "centered", "centred",
             "center_half", "middle_half", "centre_half", "center_50%",
             "middle_50%", "centre_50%", "center_half_width",
             "half_width_center":
            return [CGRect(x: area.minX + w / 2, y: area.minY + h / 2,
                           width: w, height: h)]
        case "upper_left", "top_left_quarter": return [tl]
        case "upper_right", "top_right_quarter": return [tr]
        case "lower_left", "bottom_left_quarter": return [bl]
        case "lower_right", "bottom_right_quarter": return [br]
        case "pip", "picture_in_picture", "small_corner",
             "bottom_right_small":
            // Picture-in-picture: quarter-size, bottom-right corner.
            return [CGRect(x: area.minX + area.width * 3 / 4,
                           y: area.minY + area.height * 3 / 4,
                           width: area.width / 4, height: area.height / 4)]
        case "full", "maximize", "maximise", "maximized", "fullscreen", "full_screen",
             "entire_screen", "whole_screen", "whole", "entire",
             "whole_window", "entire_window", "full_window",
             "maximize_window", "maximise_window": return [area]
        default: return []
        }
    }
}
