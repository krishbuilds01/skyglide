import AppKit
import Carbon.HIToolbox
import SwiftUI

/// One system-wide shortcut. Carbon, because it is the only way that also keeps the keys from
/// reaching the front app, and it needs no permission.
final class HotKey {
    /// In words, because not everyone reads ⌥⇧.
    static var label: String { Settings.hotKey.label }

    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    /// Option+Shift+Space. Nil when another app has it.
    init?(_ action: @escaping () -> Void) {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        guard InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue().action()
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(),
            &handler) == noErr else { return nil }
        let id = EventHotKeyID(signature: 0x5350_4456, id: 1) // "SPDV"
        guard RegisterEventHotKey(UInt32(Settings.hotKey.code), UInt32(Settings.hotKey.modifiers), id, GetApplicationEventTarget(), 0, &hotKey) == noErr else {
            // Failable init never runs deinit: the handler leaked,
            // holding an unretained pointer to a dead HotKey.
            if let handler { RemoveEventHandler(handler) }
            handler = nil
            return nil
        }
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}

/// The text box for when talking is awkward, or a way to connect while no call is up. Takes the
/// keyboard without making Skyglide the front app, and gives it back on closing.
@MainActor
final class CommandBar {
    private final class Window: NSPanel {
        var onClose: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onClose?() }
    }

    private var window: Window?
    private var outsideClicks: Any?
    var isOpen: Bool { window != nil }

    func open<V: View>(_ view: V) {
        close()
        let host = NSHostingView(rootView: view)
        let fitted = host.fittingSize
        // NaN fitting size made a NaN frame: invisible, unclosable.
        let size = CGSize(
            width: fitted.width.isFinite && fitted.width > 0
                ? fitted.width : 616,
            height: fitted.height.isFinite && fitted.height > 0
                ? fitted.height : 80)
        host.sizingOptions = []
        let mouse = NSEvent.mouseLocation
        let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        // Small or scaled displays: the 616pt box hung off both edges.
        let width = min(size.width, max(area.width, 200))
        let height = min(size.height, max(area.height, 80))
        let x = min(max(area.midX - width / 2, area.minX), max(area.minX, area.maxX - width))
        let y = min(max(area.minY + area.height * 0.16, area.minY),
                    max(area.minY, area.maxY - height))
        let window = Window(contentRect: CGRect(x: x, y: y, width: width, height: height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.contentView = host
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.onClose = { [weak self] in self?.close() }
        window.makeKeyAndOrderFront(nil)
        self.window = window
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    func close() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        window?.orderOut(nil)
        window = nil
    }
}

struct CommandBarView: View {
    @ObservedObject var agent: Agent
    let connect: () -> Void
    let submit: (String) -> Void
    let toggleMic: () -> Void
    let close: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var micOn: Bool { !agent.quiet }

    private var hint: String {
        switch agent.phase {
        case .ready: return micOn ? "The mic is on, so you can also just talk." : "The mic is off. Replies appear as text under the pointer."
        case .connecting: return "Connecting… You can already type."
        case .failed(let message): return message
        case .off, .disconnected:
            return Settings.brain == .gemini ? "Press Return to connect."
                : "Typed tasks go to your local model. Esc stops it."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 12) {
                PointerShape().fill(Brand.sky).frame(width: 17, height: 17)
                if agent.isOnCall || Settings.brain != .gemini { request } else { offline }
            }
            .frame(height: 30)
            Text(hint).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 29)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .frame(width: 560)
        .bubble(cornerRadius: 22)
        .padding(28)
    }

    @ViewBuilder private var offline: some View {
        Text("\(WakeListener.name) isn’t connected").font(.system(size: 17)).foregroundStyle(.secondary)
        Spacer()
        Button(action: connect) {
            Text("Connect")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(Capsule().fill(Color.accentColor))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.defaultAction)
    }

    @ViewBuilder private var request: some View {
        TextField("What should \(WakeListener.name) do?", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 17))
            .focused($focused)
            .onSubmit(send)
            .onChange(of: text) {
                // A pasted book sat in state and trimmed per render;
                // send() already caps at 4000.
                if text.utf8.count > 4000 {
                    // Cap after leading spaces, or the command
                    // behind a pasted indent truncated away.
                    text = Settings.trimmed(text, cap: 4000)
                }
            }
            .onExitCommand(perform: close)
            .onAppear { focused = true }
        Button(action: toggleMic) {
            Image(systemName: micOn ? "mic.fill" : "mic.slash.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(micOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.secondary))
                .frame(width: 30, height: 30)
                .background(Circle().fill(.primary.opacity(0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(micOn ? "Turn the mic off" : "Talk instead")
        .accessibilityLabel(micOn ? "Turn the mic off" : "Talk instead")
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.accentColor))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(trimmed.isEmpty ? 0.35 : 1)
        .disabled(trimmed.isEmpty)
        .accessibilityLabel("Send")
    }

    private func send() {
        guard !trimmed.isEmpty else { return }
        // A pasted megabyte went to the model whole.
        submit(String(trimmed.prefix(4000)))
    }
}
