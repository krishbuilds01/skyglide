import AppKit
import AVFoundation
import SwiftUI

enum Permissions {
    static var microphone: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var screen: Bool { CGPreflightScreenCaptureAccess() }
    static var missingCount: Int { [microphone, accessibility, screen].filter { !$0 }.count }
    static var allGranted: Bool { missingCount == 0 }

    static func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        } else {
            openSettings("Privacy_Microphone")
        }
    }

    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { openSettings("Privacy_Accessibility") }
    }

    static func requestScreen() {
        if !CGRequestScreenCaptureAccess() { openSettings("Privacy_ScreenCapture") }
    }

    static func openSettings(_ pane: String) {
        guard let url = URL(string:
            "x-apple.systempreferences:com.apple.preference.security?\(pane)")
        else { return }
        NSWorkspace.shared.open(url)
    }
}

/// The setup window. Chromeless, so the view draws everything but the close button.
@MainActor
final class SetupWindow {
    private var window: NSWindow?

    func show<V: View>(_ view: V) {
        close()
        let host = NSHostingController(rootView: view)
        host.safeAreaRegions = []
        host.sizingOptions = .preferredContentSize // grows when an error or button appears
        let window = NSWindow(contentViewController: host)
        window.title = "Skyglide"
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.level = .floating
        // The view hasn't been laid out yet, and center() would use an empty size.
        // Clamp to the visible frame: a zero/oversize fitting size on a
        // small display put the setup window half off screen.
        let fitted = host.view.fittingSize
        let area = NSScreen.main?.visibleFrame ?? .zero
        window.setContentSize(CGSize(
            width: min(max(fitted.width.isFinite ? fitted.width : 440, 320),
                       max(area.width, 320)),
            height: min(max(fitted.height.isFinite ? fitted.height : 420, 240),
                        max(area.height, 240))))
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
        window = nil
    }
}

/// Icon, title and one line of text over a soft glow; shared by both setup steps.
private struct SetupPage<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            Text(title).font(.system(size: 22, weight: .semibold)).padding(.top, 14)
            Text(subtitle).font(.system(size: 13)).foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 5)
            content.padding(.top, 24)
        }
        .padding(.horizontal, 34)
        .padding(.top, 44)
        .padding(.bottom, 26)
        .frame(width: 440)
        .foregroundStyle(.primary)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(enabled ? 1 : 0.4)
    }
}

struct APIKeyView: View {
    var initialError: String?
    let onSaved: () -> Void

    @State private var key = ""
    @State private var error: String?
    @State private var checking = false
    @FocusState private var focused: Bool

    /// Pasted keys arrive with line breaks inside; keys have no spaces.
    private var trimmed: String {
        // Same cleaning checkKey uses: a quoted/env-prefixed paste
        // passed the check but was saved raw and failed every call.
        // Cap inside cleanedKey, not prefix-512-of-spaces here.
        LiveClient.cleanedKey(key)
    }

    var body: some View {
        SetupPage(title: "Meet Skyglide", subtitle: "Talk to your Mac and it does the work.\nConnect your Gemini API key to begin.") {
            VStack(spacing: 12) {
                HStack(spacing: 9) {
                    Image(systemName: "key.fill").foregroundStyle(Color.secondary)
                    SecureField("Paste your Gemini API key", text: $key)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit(save)
                    if key.isEmpty {
                        Button("Paste") {
                            // Cap the paste: a copied book landed in
                            // state whole and re-rendered per keystroke.
                            // Cap after leading whitespace: a key
                            // pasted behind spaces truncated away.
                            key = Settings.trimmed(
                                NSPasteboard.general
                                    .string(forType: .string) ?? "",
                                cap: 512)
                        }
                            .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.accentColor)
                    }
                }
                .font(.system(size: 13))
                .padding(.horizontal, 13)
                .frame(height: 42)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                    shape.fill(Color(nsColor: .textBackgroundColor)).overlay(shape.strokeBorder(focused ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color(nsColor: .separatorColor)), lineWidth: focused ? 1.5 : 1))
                }
                if let message = error ?? initialError {
                    Label(message, systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 12)).foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                }
                Button(action: save) {
                    if checking { ProgressView().controlSize(.small).tint(.white) } else { Text("Continue") }
                }
                .buttonStyle(PrimaryButton())
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty || checking)
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill").font(.system(size: 9))
                    Text("Kept in your Keychain.")
                    Link("Get a key", destination: URL(string: "https://aistudio.google.com/apikey")!).foregroundStyle(Color.accentColor)
                }
                .font(.system(size: 12)).foregroundStyle(Color.secondary).padding(.top, 4)
            }
        }
        .onAppear { focused = true }
    }

    private func save() {
        guard !trimmed.isEmpty, !checking else { return }
        checking = true
        error = nil
        let candidate = trimmed
        Task {
            let problem = await LiveClient.checkKey(candidate)
            checking = false
            if let problem {
                error = problem
            } else if Settings.saveAPIKey(candidate) {
                onSaved()
            } else {
                error = "Couldn't save the key to the Keychain."
            }
        }
    }
}

struct PermissionsView: View {
    let onGranted: () -> Void
    @State private var microphone = Permissions.microphone
    @State private var accessibility = Permissions.accessibility
    @State private var screen = Permissions.screen
    @State private var askedForScreen = false
    @State private var done = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        SetupPage(title: "Three quick permissions", subtitle: "Tap Allow all, then turn Skyglide on in each\nSettings pane. This page updates by itself.") {
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(Array([microphone, accessibility, screen].enumerated()), id: \.offset) { _, on in
                        Capsule().fill(on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color(nsColor: .quaternaryLabelColor).opacity(0.4)))
                            .frame(width: 34, height: 5)
                    }
                    Text("\([microphone, accessibility, screen].filter { $0 }.count) of 3")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.secondary)
                        .padding(.leading, 4)
                }.padding(.bottom, 4)
                if !(microphone && accessibility && screen) {
                    Button("Allow all") {
                        if !microphone { Permissions.requestMicrophone() }
                        if !accessibility { Permissions.requestAccessibility() }
                        if !screen { askedForScreen = true; Permissions.requestScreen() }
                    }.buttonStyle(PrimaryButton()).padding(.bottom, 2)
                }
                row("mic.fill", "Microphone", "Hears what you ask for", Brand.deep, microphone, Permissions.requestMicrophone)
                row("cursorarrow.click.2", "Accessibility", "Clicks, types and scrolls", Brand.teal, accessibility, Permissions.requestAccessibility)
                row("rectangle.inset.filled.on.rectangle", "Screen Recording", "Sees what you're talking about", Brand.mint, screen) {
                    askedForScreen = true
                    Permissions.requestScreen()
                }
                Text("Already on but not detected? In Settings, select Skyglide, press −, then + and add it again.")
                    .font(.system(size: 11)).foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center).padding(.top, 2)
                if askedForScreen && !screen {
                    // macOS applies this one only to a newly started app.
                    Button("Turned it on? Relaunch to finish", action: AppDelegate.relaunch).buttonStyle(PrimaryButton()).padding(.top, 6)
                }
            }
        }
        .animation(.spring(duration: 0.35), value: [microphone, accessibility, screen, askedForScreen])
        .onReceive(timer) { _ in
            // Assign only on change: three @State writes a second
            // re-rendered the setup page for its whole lifetime.
            let (mic, ax, scr) = (Permissions.microphone,
                                  Permissions.accessibility, Permissions.screen)
            if mic != microphone { microphone = mic }
            if ax != accessibility { accessibility = ax }
            if scr != screen { screen = scr }
            if microphone && accessibility && screen && !done {
                done = true
                onGranted()
            }
        }
    }

    private func row(_ icon: String, _ title: String, _ reason: String, _ tint: Color, _ granted: Bool, _ request: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(reason).font(.system(size: 12)).foregroundStyle(Color.secondary)
            }
            Spacer()
            if granted {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(.green)
                    Text("On").font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
                }.transition(.scale.combined(with: .opacity))
            } else {
                Button("Allow", action: request)
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(Capsule().fill(Color.accentColor))
            }
        }
        .padding(13)
        .background {
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            shape.fill(Color(nsColor: .controlBackgroundColor)).overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        }
    }
}
