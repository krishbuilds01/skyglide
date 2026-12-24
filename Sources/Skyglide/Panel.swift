import AppKit
import SwiftUI

/// Liquid Glass on macOS 26, the classic blurred material before that.
/// Looked up by name because the app still builds with older SDKs.
struct Glass: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSView {
        if let type = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let glass = type.init(frame: .zero)
            glass.setValue(cornerRadius, forKey: "cornerRadius")
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = cornerRadius
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        return blur
    }

    func updateNSView(_ view: NSView, context: Context) {
        // Radius changes were ignored after first render.
        if view.className == "NSGlassEffectView" {
            view.setValue(cornerRadius, forKey: "cornerRadius")
        } else {
            view.layer?.cornerRadius = cornerRadius
        }
    }
}

/// The panel that drops down from the menu bar icon.
@MainActor
final class MenuPanel {
    private final class Window: NSPanel {
        var onClose: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onClose?() }
    }

    /// Room around the panel for its shadow.
    private static let margin: CGFloat = 24

    private var window: Window?
    private var outsideClicks: Any?
    var isOpen: Bool { window != nil }

    func open<V: View>(_ view: V, below button: NSStatusBarButton) {
        close()
        guard let anchor = button.window?.frame, let screen = button.window?.screen ?? NSScreen.main else { return }
        // Taller than the content and see-through below it, so the content can grow and
        // shrink without moving the window. Clicks on the empty part go to what is behind.
        let host = NSHostingView(rootView: view.fixedSize().padding(Self.margin).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        // Measure before switching sizing off; after that the fitting size is zero.
        let fitted = host.fittingSize.width
        let visible = screen.visibleFrame
        // Zero/NaN fitting width or a short display made a negative
        // content rect: invisible, unclosable panel.
        let width = min(max(fitted.isFinite ? fitted : 388, 200),
                        max(visible.width, 200))
        host.sizingOptions = []
        let x = min(max(anchor.midX - width / 2, visible.minX + 8 - Self.margin),
                    max(visible.minX + 8 - Self.margin,
                        visible.maxX - width - 8 + Self.margin))
        // With a hidden menu bar, as in full screen, the icon reports a place off screen.
        let top = anchor.minY > visible.midY ? min(anchor.minY, screen.frame.maxY) : visible.maxY
        let height = max(min(640, top - visible.minY), 120)
        let window = Window(contentRect: CGRect(x: x, y: top - height - 6 + Self.margin, width: width, height: height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.contentView = host
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false // would outline the whole window; the panel draws its own
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.onClose = { [weak self] in self?.close() }
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
        window.animator().alphaValue = 1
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

/// The system switch turns gray whenever another app is in front, which for a menu bar
/// panel is always.
private struct PanelSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? AnyShapeStyle(Color.green) : AnyShapeStyle(Color(nsColor: .systemGray).opacity(0.35)))
                .frame(width: 38, height: 22)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1).padding(2)
                }
                .animation(.spring(duration: 0.22), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct PanelView: View {
    private static let drawerTime = 0.22
    private static let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    @ObservedObject var agent: Agent
    @ObservedObject private var previews = VoicePreview.shared
    let changeKey: () -> Void
    let fixPermissions: () -> Void
    let connect: () -> Void
    let type: () -> Void

    @State private var speaks = Settings.voiceOutput
    @State private var screenText = Settings.screenText
    @State private var voice = Settings.voice
    @State private var showsVoices = false
    @State private var previewing: Voice?
    @State private var cursorColor = Settings.cursorColor
    @State private var speedMode = Settings.speedMode
    @State private var brain = Settings.brain
    @State private var localURL = Settings.localURL
    @State private var localModel = Settings.localModel
    @State private var wakeWord = Settings.wakeWord
    @State private var echoCancelling = Settings.echoCancellation
    @State private var shareStats = Counter.enabled
    @State private var update: String?
    @State private var showUpdate = false
    @State private var installing = false
    @State private var updatePhase = ""
    @State private var upToDate = false
    @State private var updateFailed = false
    @State private var checking = false
    @State private var recording = false
    @State private var recordingMonitor: Any?
    @State private var shortcut = Settings.hotKey.label
    private let wakeDenied = WakeListener.isDenied
    private let missingPermissions = Permissions.missingCount
    private let hasKey = Settings.apiKey != nil

    var body: some View {
        VStack(spacing: 12) {
            header
            if let update {
                Button { startInstall() } label: {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill")
                        Text(installing ? (updatePhase.isEmpty ? "Installing…" : updatePhase) : "Update available: \(update) — tap to install").font(.system(size: 12, weight: .semibold))
                        Spacer()
                    }
                    .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            card {
                row("speaker.wave.2.fill", "Voice replies", "Speaks its answers", tint: Brand.teal, on: speaks) {
                    Toggle("Voice replies", isOn: $speaks)
                }
                if speaks { voiceDrawer }
                divider
                row("text.bubble.fill", "Screen text", "Answers written on screen", tint: Brand.deep, on: screenText) {
                    Toggle("Screen text", isOn: $screenText)
                }
                divider
                row("waveform", "“Hey \(WakeListener.name)”", wakeDetail, tint: Brand.deep, on: wakeWord && !wakeDenied) {
                    Toggle("Wake word", isOn: $wakeWord)
                }
                divider
                row("ear", "Echo cancelling", "Stops Skyglide hearing itself; off if calls glitch", tint: Brand.deep, on: echoCancelling) {
                    Toggle("Echo cancelling", isOn: $echoCancelling)
                }
                divider
                row("gauge.with.dots.needle.50percent", "Speed", speedMode.title, tint: Brand.deep, on: true) {
                    HStack(spacing: 0) {
                        ForEach(SpeedMode.allCases, id: \.self) { mode in
                            Button { speedMode = mode } label: {
                                Text(mode.title).lineLimit(1).fixedSize()
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(speedMode == mode ? .white : Color.secondary)
                                    .frame(width: 62, height: 22)
                                    .background(Capsule().fill(speedMode == mode ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear)))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(Capsule().fill(Color(nsColor: .quaternaryLabelColor).opacity(0.35)))
                }
                divider
                row("cursorarrow.rays", "Cursor", cursorColor.title, tint: Brand.deep, on: true) {
                    HStack(spacing: 7) {
                        ForEach(CursorColor.allCases, id: \.self) { option in
                            Button { cursorColor = option } label: {
                                Circle().fill(option.fill)
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().strokeBorder(
                                        cursorColor == option ? Color.accentColor : Color.primary.opacity(0.25),
                                        lineWidth: cursorColor == option ? 2.5 : 1))
                            }
                            .buttonStyle(.plain)
                            .help(option.title)
                        }
                    }
                }
                .geometryGroup() // moves as one piece while the drawer opens
                divider
                row("brain", "Brain", brain.title, tint: Brand.deep, on: true) {
                    Menu {
                        ForEach(Brain.allCases, id: \.self) { option in
                            Button(option.label) { brain = option }
                        }
                    } label: {
                        Text(brain.label).font(.system(size: 12)).lineLimit(1).fixedSize()
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(Color(nsColor: .quaternaryLabelColor).opacity(0.35)))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                if brain != .gemini { localFields }
            }
            card {
                row("keyboard", "Shortcut", "Opens the type box", tint: Brand.deep, on: true) {
                    Button(recording ? "Press keys…" : shortcutSymbols) { recordShortcut() }
                        .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).lineLimit(1).fixedSize()
                        .foregroundStyle(recording ? .white : Color.primary)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(recording ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color(nsColor: .quaternaryLabelColor).opacity(0.35))))
                }
                divider
                link("key.fill", "Gemini API key", hasKey ? "Change" : "Add", tint: Brand.mint, warn: !hasKey, action: changeKey)
                if missingPermissions > 0 {
                    divider
                    link("lock.shield.fill", "Permissions", "\(missingPermissions) missing", tint: .orange, warn: true, action: fixPermissions)
                }
                divider
                row("chart.bar.fill", "Share anonymous usage stats", Counter.detail, tint: Brand.deep, on: shareStats) {
                    Toggle("Share anonymous usage stats", isOn: $shareStats)
                }
            }
            footer
        }
        .toggleStyle(PanelSwitch())
        .controlSize(.small)
        .labelsHidden()
        .padding(14)
        .frame(width: 340)
        .foregroundStyle(.primary)
        .background { Glass(cornerRadius: 20).clipShape(Self.shape) }
        .overlay(Self.shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        .background {
            // Only the part outside the panel, or it would show through the glass.
            Self.shape.fill(.black)
                .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
                .mask(Rectangle().padding(-40).overlay(Self.shape.blendMode(.destinationOut)).compositingGroup())
        }
        .task {
            Counter.start()
            update = await Update.newer()
            // Alert once per version, not on every panel open after Later.
            if let update, UserDefaults.standard.string(forKey: "updateAlertedTag") != update {
                UserDefaults.standard.set(update, forKey: "updateAlertedTag")
                showUpdate = true
            }
        }
        .alert("You're up to date", isPresented: $upToDate) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Skyglide v\(Update.current) is the latest version.")
        }
        .alert("Couldn't install the update", isPresented: $updateFailed) {
            Button("Open Releases") { NSWorkspace.shared.open(URL(string: "https://github.com/krishbuilds01/skyglide/releases/latest")!) }
            Button("Later", role: .cancel) {}
        } message: {
            Text("Download the DMG for your chip (Apple Silicon or Intel) from Releases and drag Skyglide to Applications. Your key and settings stay.")
        }
        .alert("New version available", isPresented: $showUpdate) {
            Button("Install") { startInstall() }
            Button("Later", role: .cancel) {}
        } message: {
            Text("Skyglide \(update ?? "") is out. Install downloads it, replaces this app and relaunches. macOS may ask for permissions again after updating.")
        }
        .onAppear { if speaks { VoicePreview.prefetchAll() } }
        .onDisappear { stopRecording() }
        .onChange(of: speaks) { Settings.voiceOutput = speaks; agent.voiceOutputChanged(); if speaks { VoicePreview.prefetchAll() } }
        .onChange(of: screenText) { Settings.screenText = screenText; agent.voiceOutputChanged() }
        .onChange(of: voice) { Settings.voice = voice; agent.voiceChanged() }
        .onChange(of: cursorColor) { Settings.cursorColor = cursorColor; agent.cursorColorChanged() }
        .onChange(of: speedMode) { Settings.speedMode = speedMode }
        .onChange(of: brain) { Settings.brain = brain }
        .onChange(of: localURL) {
            if localURL.count > 300 {
                // Cap after leading spaces: a pasted endpoint
                // behind them truncated to spaces and saved empty.
                localURL = Settings.trimmed(localURL, cap: 300)
            }
            Settings.localURL = localURL
        }
        .onChange(of: localModel) {
            if localModel.count > 120 {
                localModel = Settings.trimmed(localModel, cap: 120)
            }
            Settings.localModel = localModel
        }
        .onChange(of: shareStats) { Counter.setEnabled(shareStats) }
        .onChange(of: echoCancelling) { Settings.echoCancellation = echoCancelling }
        .onChange(of: wakeWord) {
            Settings.wakeWord = wakeWord
            if wakeWord, wakeDenied { Permissions.openSettings("Privacy_SpeechRecognition") }
            agent.wakeWordChanged()
        }
    }

    private func startInstall() {
        guard !installing else { return }
        installing = true
        updatePhase = "Downloading… 0%"
        Task {
            let ok = await Update.install(tag: update) { phase in updatePhase = phase }
            if !ok { installing = false; updatePhase = ""; updateFailed = true }
            // On success the app relaunches; banner stays on Installing, never
            // flips back to "Update available".
        }
    }

    private func stopRecording() {
        if let recordingMonitor { NSEvent.removeMonitor(recordingMonitor) }
        recordingMonitor = nil
        recording = false
    }

    private func recordShortcut() {
        // Second tap cancels; closing the panel mid-record used to
        // leak the monitor into the next key press anywhere in-app.
        guard !recording else { return stopRecording() }
        recording = true
        recordingMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Modifier-only presses keep waiting for the real key.
            if (54...63).contains(event.keyCode) { return nil }
            let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
            // F-keys work bare; shift-only would fire on every capital.
            let bareFunctionKey = flags.isEmpty
                && Self.functionKeyCodes.contains(event.keyCode)
            guard bareFunctionKey
                || (!flags.isEmpty && flags != [.shift]),
                  event.keyCode != 53 else {
                stopRecording()
                return nil
            }
            var carbon = 0
            var words: [String] = []
            if flags.contains(.control) { carbon |= 4096; words.append("ctrl") }
            if flags.contains(.option) { carbon |= 2048; words.append("option") }
            if flags.contains(.shift) { carbon |= 512; words.append("shift") }
            if flags.contains(.command) { carbon |= 256; words.append("cmd") }
            words.append(Self.keyName(event))
            Settings.hotKey = (Int(event.keyCode), carbon, words.joined(separator: " "))
            shortcut = Settings.hotKey.label
            stopRecording()
            return nil
        }
    }

    // F1-F20: extended keyboards report F13-F20, which were
    // rejected bare and unnamed ("key105").
    static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
        105, 107, 113, 106, 64, 79, 80, 90,
    ]

    /// Arrows and F-keys report private-use characters; name them.
    static func keyName(_ event: NSEvent) -> String {
        keyLabel(code: event.keyCode,
                 characters: event.charactersIgnoringModifiers)
    }

    static func keyLabel(code: UInt16, characters: String?) -> String {
        let named: [UInt16: String] = [
            36: "return", 48: "tab", 49: "space", 51: "delete",
            76: "enter", 115: "home", 116: "pageup", 117: "forwarddelete",
            119: "end", 121: "pagedown", 123: "left", 124: "right",
            125: "down", 126: "up",
            122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5",
            97: "f6", 98: "f7", 100: "f8", 101: "f9", 109: "f10",
            103: "f11", 111: "f12", 105: "f13", 107: "f14",
            113: "f15", 106: "f16", 64: "f17", 79: "f18",
            80: "f19", 90: "f20",
        ]
        if let name = named[code] { return name }
        // One key, one short label: a multi-character report
        // forged extra words into the saved shortcut label.
        let key = String((characters ?? "?").lowercased().prefix(2))
        return key.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value < 0xE000 }
            && !key.isEmpty ? key : "key\(code)"
    }

    private var header: some View {
        HStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("Skyglide").font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Circle().fill(status.color).frame(width: 7, height: 7)
                    Text(status.text).font(.system(size: 12)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
            callButton
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private var status: (text: String, color: Color) {
        if agent.localBusy { return ("Local model working…", .green) }
        if brain == .local { return ("Local LLM — type a task", .gray) }
        if !hasKey { return ("Add your Gemini key", .orange) }
        switch agent.phase {
        case .off: return (missingPermissions > 0 ? "Needs permissions" : "Disconnected", .orange)
        case .disconnected: return (wakeWord && !wakeDenied ? "Listening for “Hey \(WakeListener.name)”" : "Disconnected — mic off", .gray)
        case .connecting: return ("Connecting…", .orange)
        case .ready: return (agent.quiet ? "Connected, mic off" : "Connected", .green)
        case .failed(let message): return (message, .red)
        }
    }

    private var callButton: some View {
        let onCall = agent.phase == .ready || agent.phase == .connecting
        return Button {
            if brain == .local && !onCall { agent.checkLocal() }
            else if onCall { agent.hangUp() } else { connect() }
        } label: {
            Text(onCall ? "Disconnect" : "Connect")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(onCall ? Color.red : .white)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Capsule().fill(onCall ? AnyShapeStyle(Color(nsColor: .quaternaryLabelColor).opacity(0.35)) : AnyShapeStyle(Color.accentColor)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var localFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("http://127.0.0.1:11434", text: $localURL)
                .textFieldStyle(.roundedBorder).font(.system(size: 12))
            TextField("qwen2.5vl", text: $localModel)
                .textFieldStyle(.roundedBorder).font(.system(size: 12))
            Text("Local = Ollama or any OpenAI-compatible server on your Mac. Nothing is downloaded by Skyglide; a vision model (qwen2.5vl, llama3.2-vision) sees the screen, a text model works blind. Typed commands only — voice stays Gemini.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 49).padding(.trailing, 11).padding(.bottom, 10)
    }

    private var wakeDetail: String {
        wakeWord && wakeDenied ? "Allow Speech Recognition" : "Mic on while disconnected"
    }

    // MARK: Replies

    /// Both choices are named, so nobody has to guess what "off" means.
    private var replyPicker: some View {
        HStack(spacing: 0) {
            segment("Voice", value: true)
            segment("Text", value: false)
        }
        .padding(2)
        .background(Capsule().fill(Color(nsColor: .quaternaryLabelColor).opacity(0.35)))
    }

    private func segment(_ title: String, value: Bool) -> some View {
        let selected = speaks == value
        return Button { withAnimation(.easeOut(duration: Self.drawerTime)) { speaks = value } } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(selected ? .white : Color.secondary)
                .frame(width: 50, height: 22)
                .background(Capsule().fill(selected ? AnyShapeStyle(Brand.teal) : AnyShapeStyle(.clear)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var voiceDrawer: some View {
        VStack(spacing: 0) {
            DrawerRow { withAnimation(.easeOut(duration: Self.drawerTime)) { showsVoices.toggle() } } label: {
                Text("Voice")
                Spacer()
                Text(voice.title).foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(showsVoices ? 90 : 0))
            }
            VStack(spacing: 0) {
                ForEach(Voice.allCases, id: \.self) { option in
                    HStack(spacing: 6) {
                        Text(option.title)
                        Text(option.character).font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer()
                        // Loading first; the play button only appears once
                        // that voice has actually loaded.
                        if previews.isCached(option) {
                            Button {
                                previewing = option
                                Task {
                                    await VoicePreview.play(option)
                                    // Only clear our own preview: a
                                    // slower earlier tap cleared the
                                    // spinner of the voice now playing.
                                    if previewing == option {
                                        previewing = nil
                                    }
                                }
                            } label: {
                                Image(systemName: previewing == option ? "speaker.wave.2.fill" : "play.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(Brand.teal)
                            }
                            .buttonStyle(.plain)
                            .help("Preview \(option.title)")
                        } else {
                            ProgressView().controlSize(.small).frame(width: 16, height: 16)
                                .help("Loading \(option.title)…")
                        }
                        if option == voice {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Brand.teal)
                                .frame(width: 14)
                        } else {
                            Color.clear.frame(width: 14, height: 1)
                        }
                    }
                    .font(.system(size: 13))
                    .padding(.horizontal, 7)
                    .frame(maxWidth: .infinity, minHeight: 26)
                    .contentShape(Rectangle())
                    .onTapGesture { voice = option }
                    .padding(.leading, 42)
                    .padding(.trailing, 4)
                    .accessibilityAddTraits(option == voice ? .isSelected : [])
                }
            }
            .frame(height: showsVoices ? nil : 0, alignment: .top)
            .clipped()
            .opacity(showsVoices ? 1 : 0)
            .allowsHitTesting(showsVoices)
            .accessibilityHidden(!showsVoices)
        }
        .padding(.bottom, 6)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            keyCap("esc").help("Esc stops the task; Esc twice disconnects")
            Text("stops").font(.system(size: 11)).lineLimit(1).fixedSize().padding(.trailing, 8)
            Button(action: type) {
                HStack(spacing: 5) {
                    keyCap(shortcutSymbols)
                    Text("types").font(.system(size: 11)).lineLimit(1).fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Type to \(WakeListener.name) instead of talking")
            Spacer(minLength: 10)
            Button(installing ? (updatePhase.isEmpty ? "Installing…" : updatePhase) : checking ? "Checking…" : update != nil ? "Install \(update!)" : "Updates") {
                if update != nil {
                    startInstall()
                } else {
                    checking = true
                    Task {
                        update = await Update.newer(force: true)
                        checking = false
                        if update == nil { upToDate = true }
                    }
                }
            }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize().disabled(checking || installing)
            Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize().keyboardShortcut("q")
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.bottom, 1)
    }

    private var shortcutSymbols: String {
        HotKey.label.replacingOccurrences(of: "option", with: "⌥").replacingOccurrences(of: "shift", with: "⇧")
            .replacingOccurrences(of: "cmd", with: "⌘").replacingOccurrences(of: "ctrl", with: "⌃")
            .replacingOccurrences(of: "space", with: "␣").replacingOccurrences(of: " ", with: "")
    }

    private func keyCap(_ key: String) -> some View {
        Text(key).font(.system(size: 10, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 5).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .quaternaryLabelColor).opacity(0.35)))
    }

    // MARK: Pieces

    private var cardShape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }
    private var divider: some View { Divider().opacity(0.6).padding(.leading, 49) }

    private func card<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack(spacing: 0, content: content).background(cardShape.fill(Color(nsColor: .controlBackgroundColor).opacity(0.72)).overlay(cardShape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)))
    }

    private func row<V: View>(_ icon: String, _ title: String, _ detail: String?, tint: Color, on: Bool, @ViewBuilder _ control: () -> V) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(on ? .white : Color.secondary)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? AnyShapeStyle(tint) : AnyShapeStyle(Color(nsColor: .quaternaryLabelColor).opacity(0.35))))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail) }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            control().fixedSize()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
    }

    private func link(_ icon: String, _ title: String, _ value: String, tint: Color, warn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            row(icon, title, nil, tint: tint, on: true) {
                HStack(spacing: 4) {
                    Text(value).font(.system(size: 12)).foregroundStyle(warn ? AnyShapeStyle(.orange) : AnyShapeStyle(Color.secondary))
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A line inside a card, level with the row titles, that lights up under the pointer.
private struct DrawerRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { label }
                .font(.system(size: 13))
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(hovered ? 0.07 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 42)
        .padding(.trailing, 4)
        .onHover { hovered = $0 }
    }
}
