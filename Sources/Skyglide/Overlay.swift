import AppKit
import QuartzCore
import SwiftUI

/// The Skyglide pointer that follows the mouse, the caption under it, and highlights.
/// None of these windows take clicks or focus, and screenshots leave them out.
@MainActor
final class Overlay {
    enum Mood { case offline, listening, hearing, working }

    private let pointerModel = PointerModel()
    // sharingType .none: the pointer never appears in grounding shots.
    private lazy var pointer: NSPanel = {
        let panel = Self.panel(PointerView(model: pointerModel), size: CGSize(width: 72, height: 48))
        panel.sharingType = .none
        return panel
    }()
    private let captionModel = CaptionModel()
    private var caption: NSPanel?
    private var highlightPanels: [NSPanel] = []
    private var timer: Timer?
    private var displayLink: CADisplayLink?
    private let linkDriver = DisplayLinkDriver()
    private var position: CGPoint?
    private var lastStep = 0.0
    private(set) var showsPointer = false
    private var hideCaptionTask: Task<Void, Never>?
    private var hideHighlightTask: Task<Void, Never>?
    private var writePanels: [NSPanel] = []
    private var stopPanel: NSPanel?
    /// Tapping the on-screen Stop pill, Skydive-style.
    var onStop: (() -> Void)?

    func refreshCursorColor() { pointerModel.color = Settings.cursorColor }

    var mood: Mood {
        get { pointerModel.mood }
        set { if pointerModel.mood != newValue { pointerModel.mood = newValue } }
    }

    /// Mic loudness, 0 to 1. Drawn only while the user is talking.
    var level: CGFloat = 0 {
        // Quantised: a @Published write per mic chunk re-rendered the
        // bars even when the height would not visibly move.
        didSet {
            guard mood == .hearing else { return }
            let stepped = level.isFinite ? (min(1, max(0, level)) * 20).rounded() / 20 : 0
            if pointerModel.level != stepped { pointerModel.level = stepped }
        }
    }

    /// Puts the pointer on screen. Only while a call is up.
    func show() {
        startFollowing()
        pointer.orderFrontRegardless()
        showsPointer = true
    }

    /// Takes the pointer away; a caption explaining why may stay.
    func hidePointer() {
        showsPointer = false
        pointer.orderOut(nil)
        if caption == nil { stopFollowing() }
    }

    func hide() {
        hideCaption()
        clearAnnotations()
        hidePointer()
        hideStop()
    }

    /// Floating Stop pill, bottom-centre, while a call is up. The one
    /// overlay piece that takes a click.
    func showStop() {
        guard stopPanel == nil else { return }
        let size = CGSize(width: 104, height: 38)
        let panel = Self.panel(StopView { [weak self] in self?.onStop?() }, size: size)
        panel.ignoresMouseEvents = false
        let mouse = NSEvent.mouseLocation
        let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.setFrameOrigin(CGPoint(x: area.midX - size.width / 2, y: area.minY + 96))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        Self.fade(panel, to: 1)
        stopPanel = panel
    }

    func hideStop() {
        guard let panel = stopPanel else { return }
        stopPanel = nil
        Self.fade(panel, to: 0) { panel.orderOut(nil) }
    }

    /// Wipes every annotation, highlight and board at once.
    func clearAnnotations() {
        for panel in writePanels + highlightPanels {
            Self.fade(panel, to: 0) { panel.orderOut(nil) }
        }
        writePanels = []
        highlightPanels = []
    }

    private func startFollowing() {
        guard timer == nil, displayLink == nil else { return }
        follow()
        // CADisplayLink ticks with the display itself (120 Hz on ProMotion,
        // no timer coalescing lag behind a busy run loop); the timer is
        // only a fallback where no view can vend a link.
        if let view = pointer.contentView {
            let link = view.displayLink(target: linkDriver,
                                        selector: #selector(DisplayLinkDriver.tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            linkDriver.onTick = { [weak self] in self?.follow() }
            link.add(to: .main, forMode: .common)
            displayLink = link
            return
        }
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopFollowing() {
        timer?.invalidate()
        timer = nil
        displayLink?.invalidate()
        displayLink = nil
        linkDriver.onTick = nil
        position = nil
    }

    private func follow() {
        let mouse = NSEvent.mouseLocation
        let target = CGPoint(x: mouse.x + 8, y: mouse.y - 58)
        let current = position ?? target
        guard hypot(target.x - current.x, target.y - current.y) > 0.3 || position == nil else {
            if position != target { position = target; pointer.setFrameOrigin(target) }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let part = Self.catchUp(after: now - lastStep)
        lastStep = now
        let next = CGPoint(x: current.x + (target.x - current.x) * part, y: current.y + (target.y - current.y) * part)
        position = next
        pointer.setFrameOrigin(next)
        placeCaption()
    }

    /// How much of the distance to the mouse to cover. Goes by time, not by frames, or the pointer
    /// would fall behind whenever the Mac is busy and frames get dropped.
    static func catchUp(after seconds: Double) -> Double {
        guard seconds.isFinite else { return 1 }
        return 1 - exp(-min(max(seconds, 1 / 240), 0.2) / 0.008) // tau 8ms: glued to the cursor, still smooth
    }

    /// How long text stays: reading time, like Skydive's canvas duration.
    /// ~3 words a second plus a beat to notice it; short text clears fast,
    /// long text gets time to actually be read. Capped so nothing lingers.
    static func readingSeconds(_ text: String) -> Double {
        // Capped scan: split+count walked the whole growing reply per
        // streamed token, though 29 units already hit the 11 s cap
        // (bench/cont13-mac.js). No-space scripts (CJK) counted as one
        // word: characters stand in at ~6 per word.
        var words = 0, chars = 0, inWord = false, scanned = 0
        for character in text {
            // Bounded scan: a whitespace flood never reached the
            // word/char caps and was walked whole per token.
            scanned += 1
            if scanned > 20_000 { break }
            // Whitespace is not reading: 174 spaces held a caption
            // for the full 11 s cap.
            if character.isWhitespace { inWord = false; continue }
            chars += 1
            if !inWord { words += 1; inWord = true }
            if words >= 29 || chars >= 174 { return 11 }
        }
        let units = max(words, chars / 6)
        return min(11, max(2.5, 1.4 + Double(units) * 0.34))
    }

    /// Confirm text the user can actually review: head and tail kept,
    /// the middle elided, instead of a fixed panel clipping the end
    /// (where the amount/recipient usually sits).
    static func confirmMessage(_ message: String) -> String {
        // Head+tail only: trimming/counting a huge message whole
        // to keep 880 chars was waste; short ones pass through.
        // utf8.count is stored; message.count walked graphemes of
        // a huge message to decide it was huge (bench/cont16-mac.js).
        // 4400, not 2000: 600 emoji are 2400 utf8 bytes but only
        // 600 graphemes, so head 700 + tail 400 overlapped and the
        // confirm text duplicated itself with an ellipsis between.
        // ZWJ/combining graphemes break byte math entirely, so
        // the long path also needs >1100 graphemes (bounded
        // probe), guaranteeing head and tail never overlap.
        if message.utf8.count > 4400,
           message.prefix(1101).count > 1100 {
            let head = String(message.prefix(700))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let tail = String(message.suffix(400))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // A whitespace flood at one end: keep the elision
            // marker, drop the stray leading space before it.
            if head.isEmpty { return "… " + String(tail.suffix(280)) }
            if tail.isEmpty { return String(head.prefix(600)) + " …" }
            return String(head.prefix(600)) + " … " + String(tail.suffix(280))
        }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 900 else { return trimmed }
        return String(trimmed.prefix(600)) + " … " + String(trimmed.suffix(280))
    }

    /// Caption text, capped from the end: suffix(1200) first meant
    /// a reply ending in a whitespace flood showed no caption at
    /// all, though the words were right before the flood.
    static func captionText(_ text: String) -> String {
        // Fast path: the usual suffix already has words.
        let tail = String(text.suffix(1200))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty || text.utf8.count <= 1200 { return tail }
        var end = text.endIndex, scanned = 0
        while end > text.startIndex, scanned < 50_000 {
            let before = text.index(before: end)
            guard text[before].isWhitespace else { break }
            end = before
            scanned += 1
        }
        return String(text[..<end].suffix(1200))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Canvas text/colour/size, cap after leading whitespace:
    /// prefix-first lost the board (and its colour) behind spaces.
    static func writeText(_ text: String) -> String {
        String(Settings.trimmed(text, cap: 2000).prefix(600))
    }

    static func writeToken(_ token: String) -> String {
        Settings.trimmed(token, cap: 16).lowercased()
    }

    /// Highlight pill label, flattened and capped after leading
    /// whitespace: 80 spaces then "Save" read as no label.
    static func highlightLabel(_ label: String?) -> String? {
        label.map {
            String(Settings.trimmed($0, cap: 2000)
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").prefix(80))
        }
    }

    // MARK: Caption

    func showCaption(_ text: String, for seconds: Double? = nil) {
        hideCaptionTask?.cancel()
        let trimmed = Self.captionText(text)
        guard !trimmed.isEmpty else { return }
        startFollowing()
        let tail = Self.tail(trimmed)
        // Same words again (streamed chunks repeat): extend the stay,
        // skip the resize + fade restart per token.
        if let caption, captionModel.text == tail {
            // Revive too: mid fade-out the panel is ordered out under
            // us, and extending the timer alone left it invisible.
            caption.orderFrontRegardless()
            Self.fade(caption, to: 1)
            hideCaption(after: seconds ?? Self.readingSeconds(tail))
            return
        }
        captionModel.text = tail
        let size = CaptionView.size(for: captionModel.text)
        let panel = caption ?? Self.panel(CaptionView(model: captionModel), size: size)
        panel.setContentSize(size)
        captionArea = nil // size may have changed; re-centre once
        captionScreen = nil
        if caption == nil {
            caption = panel
            panel.alphaValue = 0
        }
        placeCaption()
        panel.orderFrontRegardless()
        Self.fade(panel, to: 1)
        hideCaption(after: seconds ?? Self.readingSeconds(captionModel.text))
    }

    func hideCaption(after seconds: Double = 0) {
        hideCaptionTask?.cancel()
        guard seconds > 0, seconds.isFinite else {
            if let caption { Self.fade(caption, to: 0) { caption.orderOut(nil) } }
            caption = nil
            if !showsPointer { stopFollowing() }
            return
        }
        // Clamp first: UInt64(1e300 * 1e9) traps.
        let stay = min(seconds, 120)
        hideCaptionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(stay * 1e9))
            guard !Task.isCancelled else { return }
            self?.hideCaption()
        }
    }

    /// Screen-text replies live bottom-centre, independent of the cursor,
    /// like Skydive's overlay text. Annotations go anywhere via write().
    private var captionArea: CGRect?
    private var captionScreen: CGRect?
    private func placeCaption() {
        guard let caption else { return }
        // Called on every 120 Hz follow tick; the caption only moves when
        // the pointer crosses to another display. Still on the cached
        // display means no NSScreen scan at all this tick.
        let mouse = NSEvent.mouseLocation
        if let captionScreen, captionScreen.contains(mouse), caption.frame.origin != .zero { return }
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        captionScreen = screen?.frame
        let area = screen?.visibleFrame ?? .zero
        guard area != captionArea || caption.frame.origin == .zero else { return }
        captionArea = area
        let size = caption.frame.size
        caption.setFrameOrigin(CGPoint(x: area.midX - size.width / 2, y: area.minY + 36))
    }

    /// Long replies scroll: keep the most recent words.
    static func tail(_ text: String, limit: Int = 280) -> String {
        guard limit > 0 else { return "" }
        let limit = min(limit, 1000)
        // Walk back from the end: text.count + suffix scanned the whole
        // growing reply on every streamed token.
        guard let start = text.index(text.endIndex, offsetBy: -limit, limitedBy: text.startIndex),
              start > text.startIndex else { return text }
        let end = text[start...]
        // Word-boundary trim only when the boundary is early: a
        // first space near the end threw away most of the tail.
        // Any whitespace is a boundary, not just " ": a tail cut
        // at a newline kept a partial first line.
        if let space = end.firstIndex(where: { $0.isWhitespace }),
           end.distance(from: end.startIndex, to: space) <= limit / 2 {
            return "…" + String(end[end.index(after: space)...])
        }
        return "…" + String(end)
    }

    // MARK: Highlight

    /// `rect` is in global top-left points.
    func highlight(_ rect: CGRect, label: String?) {
        // Model-supplied rect: NaN or a 100000pt box made a giant panel.
        guard rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0 else { return }
        let clamped = CGRect(
            x: min(max(rect.origin.x, -20000), 20000),
            y: min(max(rect.origin.y, -20000), 20000),
            width: min(rect.width, 4000), height: min(rect.height, 4000))
        let frame = Screen.toAppKit(clamped.insetBy(dx: -HighlightView.margin, dy: -HighlightView.margin))
        // Flattened: a newline in the label broke the pill layout.
        let label = Self.highlightLabel(label)
        let panel = Self.panel(HighlightView(label: label), size: frame.size)
        panel.setFrameOrigin(frame.origin)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        Self.fade(panel, to: 1)
        highlightPanels.append(panel)
        if highlightPanels.count > 8 { highlightPanels.removeFirst().orderOut(nil) }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((label.map { Self.readingSeconds($0) } ?? 5) * 1e9))
            guard !Task.isCancelled, let self else { return }
            Self.fade(panel, to: 0) { panel.orderOut(nil) }
            self.highlightPanels.removeAll { $0 === panel }
        }
    }

    /// Canvas annotation, Skydive-style: text anywhere on screen, independent
    /// of the cursor, many at once. `point` is global top-left. Each board
    /// fades on its own; clicks pass through.
    func write(_ text: String, at point: CGPoint, color: String = "black", size sizeName: String = "normal", seconds: Double = 0) {
        // Normalize colour/size once: the view lowercased both on
        // every render. Cap after leading whitespace (writeText).
        let text = Self.writeText(text)
        guard !text.isEmpty, point.x.isFinite, point.y.isFinite else { return }
        // " mint " / " large" missed every switch case untrimmed.
        let color = Self.writeToken(color)
        let sizeName = Self.writeToken(sizeName)
        let view = WriteView(text: text, color: color, sizeName: sizeName)
        var size = WriteView.size(for: text, sizeName: sizeName)
        let panel = Self.panel(view, size: size)
        // Keep the whole board on the display it was put on, not the
        // one the mouse happens to be on (multi-monitor boards jumped).
        var origin = Screen.toAppKit(CGRect(origin: point, size: size)).origin
        let area = (NSScreen.screens.first { $0.frame.contains(origin) }
            ?? NSScreen.screens.first { $0.frame.intersects(CGRect(origin: origin, size: size)) }
            ?? NSScreen.main)?.visibleFrame ?? .zero
        size.width = min(size.width, max(area.width, 120))
        size.height = min(size.height, max(area.height, 60))
        origin.x = max(area.minX, min(origin.x, area.maxX - size.width))
        origin.y = max(area.minY, min(origin.y, area.maxY - size.height))
        panel.setContentSize(size)
        panel.setFrameOrigin(origin)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        Self.fade(panel, to: 1)
        writePanels.append(panel)
        if writePanels.count > 12 { writePanels.removeFirst().orderOut(nil) }
        Task { [weak self] in
            let stay = seconds > 0 && seconds.isFinite ? min(seconds, 120) : Self.readingSeconds(text)
            try? await Task.sleep(nanoseconds: UInt64(stay * 1e9))
            guard !Task.isCancelled, let self else { return }
            Self.fade(panel, to: 0) { panel.orderOut(nil) }
            self.writePanels.removeAll { $0 === panel }
        }
    }

    func hideHighlight() { clearAnnotations() }

    // MARK: Confirm

    private var confirmPanel: NSPanel?
    private var confirmAnswer: CheckedContinuation<Bool, Never>?
    private var confirmTimer: Task<Void, Never>?

    /// Hard review pause before risky actions, anchored bottom-centre:
    /// the user taps Approve or Cancel. No answer in 30 s counts as Cancel.
    /// This is enforced in code, not just asked of the model.
    func confirm(_ message: String) async -> Bool {
        finishConfirm(false)
        return await withCheckedContinuation { continuation in
            confirmAnswer = continuation
            let text = Self.confirmMessage(message)
            let view = ConfirmView(message: text,
                                   approve: { [weak self] in self?.finishConfirm(true) },
                                   cancel: { [weak self] in self?.finishConfirm(false) })
            let mouse = NSEvent.mouseLocation
            let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
            // Sized to the message: a fixed 150pt panel clipped long
            // risky actions, so Approve covered text never seen.
            let width = min(420, max(area.width - 32, 280))
            let measured = (text as NSString).boundingRect(
                with: CGSize(width: width - 60, height: .infinity),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: NSFont.systemFont(ofSize: 16, weight: .semibold)])
            let height = min(max(150, ceil(measured.height) + 140),
                             max(area.height - 80, 150))
            let size = CGSize(width: width, height: height)
            let panel = Self.panel(view, size: size)
            panel.ignoresMouseEvents = false
            panel.setFrameOrigin(CGPoint(x: max(area.minX, area.midX - size.width / 2),
                                         y: min(area.minY + 90,
                                                max(area.minY, area.maxY - size.height))))
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            Self.fade(panel, to: 1)
            confirmPanel = panel
            // Stored and cancelled on answer: an unstored timer from
            // an approved confirm fired 30 s later and cancelled the
            // NEXT confirm the user was looking at.
            confirmTimer = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled else { return }
                self?.finishConfirm(false)
            }
        }
    }

    /// Esc/stop during the hard gate counts as Cancel, at once — the
    /// batch must not sit parked until the 30 s timeout.
    func cancelConfirm() { finishConfirm(false) }

    private func finishConfirm(_ approved: Bool) {
        confirmTimer?.cancel()
        confirmTimer = nil
        if let panel = confirmPanel { Self.fade(panel, to: 0) { panel.orderOut(nil) } }
        confirmPanel = nil
        confirmAnswer?.resume(returning: approved)
        confirmAnswer = nil
    }

    // MARK: Windows

    private static func fade(_ panel: NSPanel, to alpha: CGFloat, then done: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            panel.animator().alphaValue = alpha
        }, completionHandler: { MainActor.assumeIsolated { done?() } })
    }

    private static func panel<V: View>(_ view: V, size: CGSize) -> NSPanel {
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }
}

/// CADisplayLink needs an NSObject target; the overlay itself is not one.
private final class DisplayLinkDriver: NSObject {
    var onTick: (@MainActor () -> Void)?
    @objc func tick(_ link: CADisplayLink) {
        MainActor.assumeIsolated { onTick?() }
    }
}

// MARK: - Pointer

private final class PointerModel: ObservableObject {
    @Published var mood: Overlay.Mood = .offline
    @Published var level: CGFloat = 0
    @Published var color: CursorColor = Settings.cursorColor
}

extension CursorColor {
    var fill: Color {
        switch self {
        case .white: return .white
        case .black: return Color(white: 0.07)
        case .blue: return Color(red: 0.49, green: 0.77, blue: 1)
        case .green: return Color(red: 0.49, green: 0.89, blue: 0.66)
        case .red: return Color(red: 1, green: 0.6, blue: 0.6)
        case .lavender: return Color(red: 0.79, green: 0.72, blue: 1)
        }
    }
    var stroke: Color { self == .black ? .white : Color(red: 0.02, green: 0.09, blue: 0.36).opacity(0.65) }
}

private struct PointerView: View {
    @ObservedObject var model: PointerModel

    private var colors: [Color] {
        switch model.mood {
        case .offline: return [Color(white: 0.62), Color(white: 0.42)]
        case .listening, .hearing, .working: return [model.color.fill, model.color.fill]
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            PointerShape()
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(PointerShape().stroke(model.mood == .offline ? .white : model.color.stroke, style: StrokeStyle(lineWidth: 1.75, lineJoin: .round)))
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.28), radius: 2.5, y: 1.5)
                .shadow(color: colors[1].opacity(model.mood == .offline ? 0 : 0.55), radius: 7)
                .offset(x: 14, y: 10)
            Group {
                if model.mood == .hearing { LevelBars(level: model.level) }
                if model.mood == .working { Spinner(color: colors[0]) }
            }
            .offset(x: 35, y: 23)
            .transition(.scale(scale: 0.4).combined(with: .opacity))
        }
        .frame(width: 72, height: 48, alignment: .topLeading)
        .animation(.spring(duration: 0.28), value: model.mood)
    }
}

private struct LevelBars: View {
    let level: CGFloat
    private let weights: [CGFloat] = [0.55, 1, 0.75, 0.45]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(weights.indices, id: \.self) { i in
                Capsule().fill(.white).frame(width: 2.5, height: 3 + 10 * level * weights[i])
            }
        }
        .frame(width: 24, height: 17)
        .background(Capsule().fill(.black.opacity(0.62)))
        .animation(.easeOut(duration: 0.1), value: level)
    }
}

private struct Spinner: View {
    let color: Color
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .frame(width: 9, height: 9)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(.linear(duration: 0.8).repeatForever(autoreverses: false), value: turning)
            .padding(4)
            .background(Circle().fill(color))
            .onAppear { turning = true }
    }
}

// MARK: - Bubble

extension View {
    /// Dark in light mode too: these float over any app, and glass turns dark over a dark one
    /// while the text on it stays black.
    func bubble(cornerRadius: CGFloat) -> some View {
        background {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            shape.fill(Color(red: 0.07, green: 0.07, blue: 0.12).opacity(0.92))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
        }
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Caption

private final class CaptionModel: ObservableObject {
    @Published var text = ""
}

private struct CaptionView: View {
    @ObservedObject var model: CaptionModel

    /// Room around the bubble for its shadow.
    private static let margin: CGFloat = 14
    private static let padding = CGSize(width: 13, height: 9)
    private static let font = NSFont.systemFont(ofSize: 13, weight: .medium)

    /// Measured by hand: the window is sized to the text, so the text can't take its
    /// width from the window.
    static func size(for text: String) -> CGSize {
        let bounds = (text as NSString).boundingRect(with: CGSize(width: 290, height: CGFloat.infinity),
                                                     options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return CGSize(width: ceil(bounds.width) + 2 + 2 * (padding.width + margin),
                      height: ceil(bounds.height) + 2 + 2 * (padding.height + margin))
    }

    var body: some View {
        Text(model.text)
            .font(Font(Self.font))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, Self.padding.width)
            .padding(.vertical, Self.padding.height)
            .bubble(cornerRadius: 15)
            .padding(Self.margin)
            .animation(.spring(duration: 0.35, bounce: 0.25), value: model.text)
            .transition(.scale(scale: 0.92).combined(with: .opacity))
    }
}

// MARK: - Highlight

private struct HighlightView: View {
    static let margin: CGFloat = 40
    let label: String?
    @State private var settled = false

    var body: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(Brand.gradient, lineWidth: 3)
            .shadow(color: Brand.teal.opacity(0.8), radius: 9)
            .padding(Self.margin - 7)
            .scaleEffect(settled ? 1 : 1.12)
            .overlay(alignment: .top) {
                if let label, !label.isEmpty {
                    Text(label)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Brand.gradient).shadow(color: .black.opacity(0.3), radius: 4, y: 2))
                        .offset(y: 4)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.35)) { settled = true } }
    }
}


// MARK: - Write

private struct WriteView: View {
    let text: String
    var color = "black"
    var sizeName = "normal"

    private var fontSize: CGFloat { sizeName == "big" ? 28 : sizeName == "small" ? 14 : 18 }
    private var board: Color {
        switch color.lowercased() {
        case "red": return Color(red: 0.85, green: 0.16, blue: 0.16).opacity(0.92)
        case "blue": return Color(red: 0.04, green: 0.28, blue: 0.85).opacity(0.92)
        case "green": return Color(red: 0.05, green: 0.55, blue: 0.25).opacity(0.92)
        case "yellow": return Color(red: 0.95, green: 0.78, blue: 0.1).opacity(0.95)
        case "white": return Color.white.opacity(0.95)
        default: return .black.opacity(0.88)
        }
    }
    private var ink: Color { ["yellow", "white"].contains(color.lowercased()) ? .black : .white }

    static func size(for text: String, sizeName: String = "normal") -> CGSize {
        let font = NSFont.systemFont(ofSize: sizeName == "big" ? 28 : sizeName == "small" ? 14 : 18, weight: .semibold)
        let bounds = (text as NSString).boundingRect(with: CGSize(width: 420, height: CGFloat.infinity),
                                                     options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return CGSize(width: ceil(bounds.width) + 36, height: ceil(bounds.height) + 28)
    }

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(board)
                .shadow(color: .black.opacity(0.35), radius: 12, y: 4))
    }
}

private struct ConfirmView: View {
    let message: String
    let approve: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review before I continue")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Cancel", action: cancel)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .background(Capsule().fill(.white.opacity(0.16)))
                    .foregroundStyle(.white)
                Button("Approve", action: approve)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .bubble(cornerRadius: 20)
        .padding(10)
    }
}


private struct StopView: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 2.5).fill(.red).frame(width: 11, height: 11)
                Text("Stop").font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(width: 104, height: 38)
            .background(Capsule().fill(Color.black.opacity(0.82)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
