import AppKit
import Combine

@main
enum Main {
    @MainActor static func main() {
        let delegate = AppDelegate()
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let agent = Agent()
    private let setup = SetupWindow()
    private let panel = MenuPanel()
    private let bar = CommandBar()
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var settingUp = false
    private var phaseWatcher: AnyCancellable?
    private var scheduleTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()
        NSApp.mainMenu = Self.editMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarIcon()
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        statusItem = item

        // Dimmed while no call is up.
        phaseWatcher = agent.$phase.sink { [weak item] phase in item?.button?.appearsDisabled = phase != .ready }

        hotKey = HotKey { [weak self] in MainActor.assumeIsolated { self?.toggleBar() } }
        NotificationCenter.default.addObserver(forName: .hotKeyChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // Release the old one first: registering the same combo
                // while it is still held fails, and the shortcut died.
                self?.hotKey = nil
                self?.hotKey = HotKey { [weak self] in MainActor.assumeIsolated { self?.toggleBar() } }
            }
        }
        agent.onKeyRejected = { [weak self] reason in self?.askForKey(error: reason) }
        // An open text box has the keyboard and would get what Skyglide types.
        agent.onTask = { [weak self] in self?.bar.close() }
        // Scheduled routines: check every 30 s, fire through the same
        // submit path as the type box (confirm gate still applies).
        scheduleTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for entry in Schedules.due() {
                    // Routine deleted after scheduling: an empty
                    // instruction made the model improvise a task.
                    // Newlines count as empty, and cap after
                    // leading whitespace: a hand-edited routine
                    // of blank lines submitted an empty task.
                    let steps = Settings.trimmed(
                        Routines.peek(entry.name) ?? "", cap: 4000)
                    guard !steps.isEmpty else { continue }
                    if !self.agent.isOnCall, Settings.brain == .gemini { self.agent.start() }
                    self.agent.submit(
                        "Run my saved routine \"\(entry.name)\" now: "
                        + steps)
                }
            }
        }
        // A 30 s check need not wake the CPU on the exact second.
        scheduleTimer?.tolerance = 5
        begin()
    }

    /// Opening the app again while it runs: finish setup, or show the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // Setup already open: begin() re-showed a fresh setup window
        // and wiped the half-typed key.
        if settingUp { return false }
        if agent.phase == .off { begin() } else if !panel.isOpen { togglePanel() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { agent.stop() }

    /// Key, then permissions, then just the cursor.
    private func begin() {
        if Settings.brain == .local {
            guard Permissions.allGranted else { return askForPermissions() }
            setup.close()
            settingUp = false
            return agent.checkLocal()
        }
        guard Settings.apiKey != nil else { return askForKey() }
        guard Permissions.allGranted else { return askForPermissions() }
        setup.close()
        agent.start(announce: settingUp)
        settingUp = false
    }

    private func askForKey(error: String? = nil) {
        settingUp = true
        bar.close()
        setup.show(APIKeyView(initialError: error) { [weak self] in self?.begin() })
    }

    private func askForPermissions() {
        settingUp = true
        setup.show(PermissionsView { [weak self] in self?.begin() })
    }

    private static var relaunching = false
    static func relaunch() {
        // Double tap spawned two copies racing to terminate this one.
        guard !relaunching else { return }
        relaunching = true
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { app, _ in
            // Only quit once the new copy is up: a failed open used to
            // terminate the only running Skyglide.
            guard app != nil else {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { relaunching = false }
                }
                return
            }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    // MARK: Text box

    private func toggleBar() {
        guard !bar.isOpen else { return bar.close() }
        guard (Settings.apiKey != nil || Settings.brain != .gemini),
              Permissions.allGranted else { return begin() }
        panel.close()
        agent.pauseForTyping()
        bar.open(CommandBarView(agent: agent, connect: { [weak self] in self?.agent.start() }, submit: { [weak self] text in
            // Closed first, so the keyboard is back with the front app before anything is typed there.
            self?.bar.close()
            self?.agent.submit(text)
        }, toggleMic: { [weak self] in
            guard let self else { return }
            self.agent.setQuiet(!self.agent.quiet)
        }, close: { [weak self] in self?.bar.close() }))
    }

    // MARK: Menu bar

    @objc private func togglePanel() {
        guard !panel.isOpen, let button = statusItem?.button else { return panel.close() }
        bar.close()
        func closing(_ action: @escaping () -> Void) -> () -> Void {
            { [weak self] in self?.panel.close(); action() }
        }
        panel.open(PanelView(agent: agent,
                             changeKey: closing { [weak self] in self?.askForKey() },
                             fixPermissions: closing { [weak self] in self?.askForPermissions() },
                             connect: { [weak self] in
                                 // Setup opens its own window; the panel would sit on top of it.
                                 if Settings.apiKey == nil || !Permissions.allGranted { self?.panel.close() }
                                 self?.begin()
                             },
                             type: { [weak self] in self?.toggleBar() }),
                   below: button)
    }

    /// Just the cursor in the menu bar, as a template so macOS tints it.
    static func menuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(PointerShape().path(in: CGRect(x: 3, y: 2, width: 12, height: 14)).cgPath)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Skyglide"
        return image
    }

    /// Never visible, but without it Cmd+V does nothing in the key field.
    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(holder)
        return main
    }
}
