import AppKit
import SwiftUI

/// The Skyglide pointer that follows the mouse, the caption under it, and highlights.
/// None of these windows take clicks or focus, and screenshots leave them out.
@MainActor
final class Overlay {
    enum Mood { case offline, listening, hearing, working }

    private let pointerModel = PointerModel()
    private lazy var pointer = Self.panel(PointerView(model: pointerModel), size: CGSize(width: 72, height: 48))
    private let captionModel = CaptionModel()
    private var caption: NSPanel?
    private var highlightPanel: NSPanel?
    private var timer: Timer?
    private var position: CGPoint?
    private var lastStep = 0.0
    private(set) var showsPointer = false
    private var hideCaptionTask: Task<Void, Never>?
    private var hideHighlightTask: Task<Void, Never>?
    private var writePanel: NSPanel?
    private var hideWriteTask: Task<Void, Never>?

    var mood: Mood {
        get { pointerModel.mood }
        set { if pointerModel.mood != newValue { pointerModel.mood = newValue } }
    }

    /// Mic loudness, 0 to 1. Drawn only while the user is talking.
    var level: CGFloat = 0 {
        didSet { if mood == .hearing { pointerModel.level = level } }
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
        hideHighlight()
        hidePointer()
    }

    private func startFollowing() {
        guard timer == nil else { return }
        follow()
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopFollowing() {
        timer?.invalidate()
        timer = nil
        position = nil
    }

    private func follow() {
        let mouse = NSEvent.mouseLocation
        let target = CGPoint(x: mouse.x + 8, y: mouse.y - 58)
        let current = position ?? target
        guard hypot(target.x - current.x, target.y - current.y) > 0.3 || position == nil else { return }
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
    static func catchUp(after seconds: Double) -> Double { 1 - exp(-min(max(seconds, 1 / 120), 0.2) / 0.025) }

    // MARK: Caption

    func showCaption(_ text: String, for seconds: Double? = nil) {
        hideCaptionTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        startFollowing()
        captionModel.text = Self.tail(trimmed)
        let size = CaptionView.size(for: captionModel.text)
        let panel = caption ?? Self.panel(CaptionView(model: captionModel), size: size)
        panel.setContentSize(size)
        if caption == nil {
            caption = panel
            panel.alphaValue = 0
        }
        placeCaption()
        panel.orderFrontRegardless()
        Self.fade(panel, to: 1)
        if let seconds { hideCaption(after: seconds) }
    }

    func hideCaption(after seconds: Double = 0) {
        hideCaptionTask?.cancel()
        guard seconds > 0 else {
            if let caption { Self.fade(caption, to: 0) { caption.orderOut(nil) } }
            caption = nil
            if !showsPointer { stopFollowing() }
            return
        }
        hideCaptionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            guard !Task.isCancelled else { return }
            self?.hideCaption()
        }
    }

    /// Under the pointer, flipped or shifted where the screen ends.
    private func placeCaption() {
        guard let caption, let position else { return }
        let size = caption.frame.size
        let mouse = NSEvent.mouseLocation
        let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        var origin = CGPoint(x: position.x, y: position.y - size.height + 22)
        if origin.y < area.minY { origin.y = mouse.y + 6 }
        origin.x = max(area.minX, min(origin.x, area.maxX - size.width))
        caption.setFrameOrigin(origin)
    }

    /// Long replies scroll: keep the most recent words.
    static func tail(_ text: String, limit: Int = 280) -> String {
        guard text.count > limit else { return text }
        let end = text.suffix(limit)
        return "…" + (end.firstIndex(of: " ").map { String(end[end.index(after: $0)...]) } ?? String(end))
    }

    // MARK: Highlight

    /// `rect` is in global top-left points.
    func highlight(_ rect: CGRect, label: String?) {
        hideHighlight()
        let frame = Screen.toAppKit(rect.insetBy(dx: -HighlightView.margin, dy: -HighlightView.margin))
        let panel = Self.panel(HighlightView(label: label), size: frame.size)
        panel.setFrameOrigin(frame.origin)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        Self.fade(panel, to: 1)
        highlightPanel = panel
        hideHighlightTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.hideHighlight()
        }
    }

    /// Skydive-style annotation: white writing on a black board, placed at a point.
    /// `point` is global top-left. Fades by itself; clicks pass through.
    func write(_ text: String, at point: CGPoint) {
        hideWriteTask?.cancel()
        writePanel?.orderOut(nil)
        let view = WriteView(text: text)
        let size = WriteView.size(for: text)
        let panel = Self.panel(view, size: size)
        let frame = Screen.toAppKit(CGRect(origin: point, size: size))
        panel.setFrameOrigin(frame.origin)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        Self.fade(panel, to: 1)
        writePanel = panel
        hideWriteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard !Task.isCancelled, let self, let panel = self.writePanel else { return }
            Self.fade(panel, to: 0) { panel.orderOut(nil) }
            self.writePanel = nil
        }
    }

    func hideHighlight() {
        hideHighlightTask?.cancel()
        if let panel = highlightPanel { Self.fade(panel, to: 0) { panel.orderOut(nil) } }
        highlightPanel = nil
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

// MARK: - Pointer

private final class PointerModel: ObservableObject {
    @Published var mood: Overlay.Mood = .offline
    @Published var level: CGFloat = 0
}

private struct PointerView: View {
    @ObservedObject var model: PointerModel

    private var colors: [Color] {
        switch model.mood {
        case .offline: return [Color(white: 0.62), Color(white: 0.42)]
        // The logo cursor: flat navy blob, same as the app icon.
        case .listening, .hearing, .working: return [Brand.ink, Brand.ink]
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if model.mood == .hearing || model.mood == .listening {
                ListeningOrb(level: model.mood == .hearing ? model.level : 0.25)
                    .offset(x: 8, y: 4)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            } else {
            PointerShape()
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(PointerShape().stroke(.white, style: StrokeStyle(lineWidth: 1.75, lineJoin: .round)))
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.28), radius: 2.5, y: 1.5)
                .shadow(color: colors[1].opacity(model.mood == .offline ? 0 : 0.55), radius: 7)
                .offset(x: 14, y: 10)
            }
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

/// While the user speaks the cursor becomes a listening orb: navy core, sky rings
/// that breathe with the voice level.
private struct ListeningOrb: View {
    let level: CGFloat
    @State private var pulse = false

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { ring in
                Circle()
                    .stroke(Brand.sky.opacity(ring == 0 ? 0.8 : 0.4), lineWidth: 2)
                    .frame(width: 26 + CGFloat(ring) * 12, height: 26 + CGFloat(ring) * 12)
                    .scaleEffect(1 + level * 0.35 + (pulse ? 0.06 : 0))
            }
            Circle().fill(Brand.ink).frame(width: 22, height: 22)
                .overlay(Circle().stroke(.white, lineWidth: 1.75))
                .shadow(color: Brand.deep.opacity(0.55), radius: 7)
            HStack(spacing: 2) {
                ForEach([0.55, 1.0, 0.75, 0.45], id: \.self) { w in
                    Capsule().fill(.white).frame(width: 2.5, height: 3 + 9 * level * w)
                }
            }
        }
        .frame(width: 44, height: 44)
        .animation(.easeOut(duration: 0.1), value: level)
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } }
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
    private static let font = NSFont.systemFont(ofSize: 18, weight: .semibold)

    static func size(for text: String) -> CGSize {
        let bounds = (text as NSString).boundingRect(with: CGSize(width: 420, height: CGFloat.infinity),
                                                     options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        return CGSize(width: ceil(bounds.width) + 36, height: ceil(bounds.height) + 28)
    }

    var body: some View {
        Text(text)
            .font(Font(Self.font))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.black.opacity(0.88))
                .shadow(color: .black.opacity(0.35), radius: 12, y: 4))
    }
}
