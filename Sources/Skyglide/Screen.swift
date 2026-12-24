import AppKit
import ScreenCaptureKit
import Vision

/// A screenshot plus the display area it covers, in global top-left points
/// (the space CGEvent and the Accessibility API use).
struct Frame: @unchecked Sendable { // CGImage is immutable
    let bounds: CGRect
    let image: CGImage

    func jpeg() throws -> Data {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.55]) else {
            throw ActionError("Couldn't encode the screenshot")
        }
        return data
    }

    /// A tiny gray version, to tell whether the screen changed since another frame.
    var fingerprint: [UInt8] { Self.fingerprint(of: image) }

    private static let graySpace = CGColorSpaceCreateDeviceGray()

    static func fingerprint(of image: CGImage) -> [UInt8] {
        let width = 48, height = 30
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                    space: graySpace, bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.interpolationQuality = .medium
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pixels
    }

    /// True when any part of the picture moved noticeably. A blinking caret or clock doesn't count.
    static func changed(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return true }
        var moved = 0
        for i in a.indices where abs(Int(a[i]) - Int(b[i])) > 10 {
            moved += 1
            if moved >= 4 { return true }
        }
        return false
    }

    /// The changed region between two fingerprints, normalized 0...1, padded.
    /// Nil when most of the screen changed (send the whole frame then).
    static func changedRegion(_ a: [UInt8], _ b: [UInt8]) -> CGRect? {
        diff(a, b).region
    }

    /// Changed-or-not and the changed region in one scan: the frame
    /// stream asked both questions back to back and paid two passes
    /// over the fingerprint per diff frame (bench/cont6-mac.js).
    static func diff(_ a: [UInt8], _ b: [UInt8])
        -> (changed: Bool, region: CGRect?) {
        guard a.count == b.count else { return (true, nil) }
        guard a.count == 48 * 30 else { return (changed(a, b), nil) }
        var moved = 0
        var minX = 48, minY = 30, maxX = -1, maxY = -1
        for y in 0..<30 { for x in 0..<48 {
            if abs(Int(a[y * 48 + x]) - Int(b[y * 48 + x])) > 10 {
                moved += 1
                let expanded = x < minX || x > maxX
                    || y < minY || y > maxY
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
                // The padded box only grows: once it covers 60% and
                // enough moved, the answer is fixed (full frame).
                // An app switch paid the whole 1440-cell scan anyway.
                // Checked only when the box grew, or the check itself
                // ate the saving (bench/cont21-mac.js).
                if expanded, moved >= 4 {
                    let w = min(47, maxX + 3) - max(0, minX - 3) + 1
                    let h = min(29, maxY + 3) - max(0, minY - 3) + 1
                    if Double(w * h) >= 0.6 * 48 * 30 {
                        return (true, nil)
                    }
                }
            }
        } }
        guard maxX >= 0 else { return (false, nil) }
        let pad = 3
        let x0 = max(0, minX - pad), y0 = max(0, minY - pad)
        let x1 = min(47, maxX + pad), y1 = min(29, maxY + pad)
        let rect = CGRect(x: Double(x0) / 48, y: Double(y0) / 30,
                          width: Double(x1 - x0 + 1) / 48, height: Double(y1 - y0 + 1) / 30)
        return (moved >= 4, rect.width * rect.height < 0.6 ? rect : nil)
    }

    /// Normalized region to pixels, clamped to the picture: a
    /// region hanging off an edge cropped to nothing instead of
    /// to the part that exists, and a sub-pixel region (a tiny
    /// look_region zoom) cropped to nothing at all. At least
    /// one pixel, always inside.
    private func pixelRect(_ rect: CGRect) -> CGRect? {
        let rect = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard rect.width > 0, rect.height > 0,
              image.width > 0, image.height > 0 else { return nil }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let x = min(max(rect.minX * width, 0), width - 1)
        let y = min(max(rect.minY * height, 0), height - 1)
        return CGRect(x: x, y: y,
                      width: min(max(1, rect.width * width), width - x),
                      height: min(max(1, rect.height * height),
                                  height - y))
    }

    /// This frame cropped to a normalized region, as JPEG.
    func jpeg(crop rect: CGRect) -> Data? {
        guard let pixels = pixelRect(rect),
              let cropped = image.cropping(to: pixels) else { return nil }
        return NSBitmapImageRep(cgImage: cropped).representation(using: .jpeg, properties: [.compressionFactor: 0.6])
    }

    /// This frame cropped to a normalized region, bounds narrowed to
    /// match, so observe can hand the model the zoom it asked for
    /// instead of the whole screen again.
    func cropped(to rect: CGRect) -> Frame? {
        guard let pixels = pixelRect(rect),
              let cut = image.cropping(to: pixels) else { return nil }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        return Frame(bounds: CGRect(
                        x: bounds.minX + pixels.minX / width * bounds.width,
                        y: bounds.minY + pixels.minY / height * bounds.height,
                        width: pixels.width / width * bounds.width,
                        height: pixels.height / height * bounds.height),
                     image: cut)
    }

    /// Text on screen with its position, read on this Mac. For apps that expose no controls.
    func readText() -> [ScreenElement] {
        let request = VNRecognizeTextRequest()
        // Bonus labels only (the picture goes too): accurate OCR with
        // language detection took several times longer on sparse screens.
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image).perform([request])
        // Cap after skipping empty results: prefix(80) first dropped
        // every line past 80 even when half of those had no candidate.
        var found: [ScreenElement] = []
        for result in (request.results ?? []).prefix(500) {
            if found.count >= 80 { break }
            guard let candidate = result.topCandidates(1).first,
                  // A low-confidence read is a wrong label at a
                  // real spot; the model clicks it by name.
                  candidate.confidence >= 0.3 else { continue }
            // One line, capped before splitting, like OmniParser:
            // a newline in OCR text forged extra element lines.
            let label = String(candidate.string.prefix(200)
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").prefix(60))
            guard !label.isEmpty else { continue }
            let box = result.boundingBox // 0...1, from the bottom left
            guard box.midX.isFinite, box.midY.isFinite else { continue }
            // Vision boxes can hang off the edge; unclamped centres
            // became 1004s (or trapped Int on a wild value).
            func axis(_ v: CGFloat) -> Int {
                Int(min(Screen.normalizedMax, max(0, v * Screen.normalizedMax)).rounded())
            }
            let element = ScreenElement(role: "Text", label: label,
                                        x: axis(box.midX),
                                        y: axis(1 - box.midY))
            // The same line read twice at one spot is one label.
            if found.contains(where: {
                $0.label == label && abs($0.x - element.x) <= 6
                    && abs($0.y - element.y) <= 6
            }) { continue }
            found.append(element)
        }
        return found
    }
}

/// Decides when the screen has finished reacting to an action, so a fast app isn't kept
/// waiting as long as a slow one.
struct Settling {
    /// How long the picture has to hold still once it has changed.
    let quiet: Double
    /// When to stop waiting either way: something keeps moving, or nothing ever did.
    let limit: Double
    private let before: [UInt8]
    private var last: [UInt8]
    private var lastChange = 0.0
    private var reacted = false

    init(quiet: Double, limit: Double, before: [UInt8]) {
        // NaN quiet never settled; wild values clamped to sane waits.
        self.quiet = quiet.isFinite ? min(max(quiet, 0), 10) : 0.12
        self.limit = limit.isFinite ? min(max(limit, 0), 30) : 2
        (self.before, last) = (before, before)
    }

    /// `time` counts from the end of the action.
    mutating func isDone(_ glimpse: [UInt8], at time: Double) -> Bool {
        guard time.isFinite else { return true }
        // A backwards clock put lastChange in the future and the
        // screen never counted as quiet until the limit.
        let time = max(0, time)
        if lastChange > time { lastChange = time }
        if Frame.changed(glimpse, last) { (last, lastChange) = (glimpse, time) }
        // Once reacted, the before-scan can never change the answer;
        // most polls run in that state and paid both scans anyway.
        if !reacted, Frame.changed(glimpse, before) { reacted = true }
        return time >= limit || (reacted && time - lastChange >= quiet)
    }
}

enum Screen {
    /// Coordinates exchanged with the model run 0...999 on both axes.
    static let normalizedMax: CGFloat = 999

    static var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    /// Settle polls ask which display the pointer is on every 30 ms;
    /// the display list only changes on plug/unplug. 500 ms cache,
    /// keyed by nothing: a hot-plug is picked up on the next ask.
    @MainActor private static var displayCache: (at: Double, ids: [CGDirectDisplayID])?

    @MainActor static func displays() -> [CGDirectDisplayID] {
        // Monotonic clock: a Date reset made the cache fresh forever.
        let now = ProcessInfo.processInfo.systemUptime
        if let displayCache, now - displayCache.at < 0.5 {
            return displayCache.ids
        }
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        let list = Array(ids.prefix(Int(count)))
        displayCache = (now, list)
        return list
    }

    /// Nearest display to a point, by edge distance. CGRect
    /// .contains excludes the max edges, so a pointer parked on a
    /// second display's right or bottom edge fell back to the
    /// main display and every capture/click mapped there instead.
    static func nearestDisplayIndex(point: CGPoint,
                                    bounds: [CGRect]) -> Int? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        var best: Int?
        var bestDistance = Double.infinity
        for (index, rect) in bounds.enumerated()
        where rect.width > 0 && rect.height > 0
            && rect.minX.isFinite && rect.minY.isFinite {
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            let distance = Double(dx * dx + dy * dy)
            if distance < bestDistance {
                (best, bestDistance) = (index, distance)
            }
        }
        return best
    }

    @MainActor static func displayUnderPointer() -> CGDirectDisplayID {
        let ids = displays()
        if let index = nearestDisplayIndex(
            point: pointer, bounds: ids.map { CGDisplayBounds($0) }) {
            return ids[index]
        }
        return CGMainDisplayID()
    }

    /// A display without Skyglide's own windows. No warm SCStream: a
    /// continuous capture would film the idle screen around the clock
    /// (privacy + battery) for a saving the cached SCContentFilter below
    /// already mostly gives; frames are taken on change only, MEDIUM.
    @MainActor static func capture(_ named: CGDirectDisplayID? = nil) async throws -> Frame {
        let display = named ?? displayUnderPointer()
        // Grounding shots hide the cursor: no blob over the target.
        return Frame(bounds: CGDisplayBounds(display),
              image: try await picture(of: display, maxSide: Settings.speedMode.screenshotSide,
                                       showsCursor: false))
    }

    /// A cheap, tiny look at the display the pointer is on, to notice changes.
    @MainActor static func glimpse() async -> [UInt8]? { await glimpse(on: displayUnderPointer()) }

    /// Same, on a named display: the settle baseline for a click on a
    /// pinned monitor must picture that monitor, and can then be taken
    /// while the cursor is still gliding there instead of after it lands.
    static func glimpse(on display: CGDirectDisplayID) async -> [UInt8]? {
        (try? await picture(of: display, maxSide: 192, showsCursor: false)).map(Frame.fingerprint(of:))
    }

    /// One part of a display, or all of it, in full quality. `area` is in global top-left points.
    static func still(of display: CGDirectDisplayID, area: CGRect) async throws -> CGImage {
        try await picture(of: display, area: area, maxSide: .infinity, showsCursor: false)
    }

    /// What to leave out of a picture. Looking it up takes 30 to 50 ms, half as long as the
    /// picture itself, so it is kept until the display changes.
    @MainActor private static var filters: [CGDirectDisplayID: (filter: SCContentFilter, bounds: CGRect)] = [:]
    /// Concurrent asks for the same picture (diff frame + observe racing)
    /// share one capture instead of paying SCScreenshotManager twice.
    @MainActor private static var inFlight: [String: (UUID, Task<CGImage, Error>)] = [:]

    @MainActor private static func picture(of display: CGDirectDisplayID, area: CGRect? = nil, maxSide: CGFloat, showsCursor: Bool) async throws -> CGImage {
        // Cheap integer key: debugDescription of the rect per capture
        // built a formatted string just to look up a dictionary.
        // Fractional areas truncated to the same key shared the wrong
        // capture; NaN trapped the Int conversion outright.
        func part(_ v: CGFloat?) -> String {
            guard let v, v.isFinite else { return "-1" }
            // A huge finite area trapped the Int conversion.
            return String(Int(min(max((v * 2).rounded(), -2_000_000), 2_000_000)))
        }
        let key = "\(display)|\(part(area?.minX)),\(part(area?.minY)),\(part(area?.width))x\(part(area?.height))|\(part(maxSide.isFinite ? maxSide : nil))|\(showsCursor)"
        if let running = inFlight[key] { return try await running.1.value }
        let token = UUID()
        let task = Task { // inherits MainActor isolation
            // Leave the table before returning: a caller arriving
            // after completion but before the creator resumes used
            // to join the finished capture and get a stale frame
            // (or a stale error) instead of a fresh picture.
            defer {
                if inFlight[key]?.0 == token { inFlight[key] = nil }
            }
            return try await takePicture(of: display, area: area, maxSide: maxSide, showsCursor: showsCursor)
        }
        inFlight[key] = (token, task)
        return try await task.value
    }

    @MainActor private static func takePicture(of display: CGDirectDisplayID, area: CGRect?, maxSide: CGFloat, showsCursor: Bool) async throws -> CGImage {
        let bounds = CGDisplayBounds(display)
        // NaN/zero/off-display area trapped Int(width * scale) or
        // asked ScreenCaptureKit for an empty picture.
        let area = (area ?? bounds).intersection(bounds)
        guard area.width > 0, area.height > 0,
              area.minX.isFinite, area.minY.isFinite else {
            throw ActionError("No display to capture")
        }
        func take(_ filter: SCContentFilter) async throws -> CGImage {
            let wanted = maxSide.isFinite && maxSide > 0
                ? maxSide / max(area.width, area.height) : CGFloat(filter.pointPixelScale)
            let scale = min(CGFloat(filter.pointPixelScale), wanted)
            let config = SCStreamConfiguration()
            config.sourceRect = area.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            config.width = max(1, Int(area.width * scale))
            config.height = max(1, Int(area.height * scale))
            config.showsCursor = showsCursor
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
        if let kept = filters[display], kept.bounds == bounds, let image = try? await take(kept.filter) { return image }

        filters[display] = nil
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let shareable = content.displays.first(where: { $0.displayID == display }) else { throw ActionError("No display to capture") }
        let own = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: shareable, excludingApplications: own, exceptingWindows: [])
        // Without a window on screen Skyglide isn't listed, and one opened later would show up.
        if !own.isEmpty { filters[display] = (filter, bounds) }
        return try await take(filter)
    }

    static func toScreen(x: Double, y: Double, in bounds: CGRect) -> CGPoint {
        // NaN slipped through min/max into a NaN click point.
        let nx = x.isFinite ? min(max(CGFloat(x), 0), normalizedMax) / normalizedMax : 0.5
        let ny = y.isFinite ? min(max(CGFloat(y), 0), normalizedMax) / normalizedMax : 0.5
        // Degenerate bounds mapped clicks outside the display.
        guard bounds.minX.isFinite, bounds.minY.isFinite,
              bounds.width > 1, bounds.height > 1 else {
            return CGPoint(x: bounds.minX.isFinite ? bounds.minX : 0,
                           y: bounds.minY.isFinite ? bounds.minY : 0)
        }
        return CGPoint(x: bounds.minX + (nx * (bounds.width - 1)).rounded(),
                       y: bounds.minY + (ny * (bounds.height - 1)).rounded())
    }

    /// The very corner of a screen can be set to open Quick Note, Mission Control and the like.
    /// A few points further in is still on anything that sits there.
    static func avoidingHotCorner(_ point: CGPoint, in bounds: CGRect) -> CGPoint {
        guard point.x.isFinite, point.y.isFinite,
              bounds.minX.isFinite, bounds.minY.isFinite,
              bounds.width > 12, bounds.height > 12 else { return point }
        let margin: CGFloat = 5
        let inner = bounds.insetBy(dx: margin, dy: margin)
        let x = min(max(point.x, inner.minX), inner.maxX - 1), y = min(max(point.y, inner.minY), inner.maxY - 1)
        // Along an edge the pointer may go all the way: that is how a hidden Dock or menu bar comes up.
        return x != point.x && y != point.y ? CGPoint(x: x, y: y) : point
    }

    static func toNormalized(_ point: CGPoint, in bounds: CGRect) -> (x: Int, y: Int) {
        // Clamped: a centre a point outside the display (partially
        // off-screen control) must not become a 1004 the click then
        // clamps back onto a different spot than the label promised.
        func axis(_ v: CGFloat, _ origin: CGFloat, _ size: CGFloat) -> Int {
            guard size > 1, v.isFinite, origin.isFinite, size.isFinite else { return 0 }
            return Int(min(normalizedMax, max(0, (v - origin) / (size - 1) * normalizedMax)).rounded())
        }
        return (axis(point.x, bounds.minX, bounds.width), axis(point.y, bounds.minY, bounds.height))
    }

    /// Global top-left points to AppKit's bottom-left space.
    static func toAppKit(_ rect: CGRect) -> CGRect {
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        return CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}

struct ActionError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
