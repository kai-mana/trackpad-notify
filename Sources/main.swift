import AppKit
import SwiftUI
import ServiceManagement
import OSLog

@MainActor
final class MenuApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "TrackpadNotify", category: "listener")
    private let defaults = UserDefaults.standard
    private let zulip = ZulipListener()
    private let menu = NSMenu()
    private let picker = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow],
                                 backing: .buffered, defer: true)
    private let explorer = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow],
                                   backing: .buffered, defer: true)
    private let previewStatus = PreviewStatus()
    private var item: NSStatusItem!
    private var timer: Timer?
    private var codex: CodexEvents?
    private var codexRetryAt = 0.0
    private var store: DeliveryStore?
    private var retryAt = 0.0
    private let contacts = ContactMonitor()
    private var icon: StatusIcon?
    private lazy var taps = TapQueue { [weak self] pattern, color, volumePercent in
        return await MenuApp.runTapHelper(pattern, volumePercent: volumePercent) { strength in
            self?.log.debug("Actuator accepted \(pattern.rawValue, privacy: .public) pulse (\(color.rawValue, privacy: .public))")
            if let self, self.previewStatus.playing == pattern {
                self.previewStatus.pulseIndex = (self.previewStatus.pulseIndex ?? -1) + 1
            }
            self?.icon?.didActuate(strength: strength, color: color)
        }
    }
    private var storeIssue: StoreError?
    private var suspended = Set<String>()
    private var loginError: String?
    private var observers: [NSObjectProtocol] = []
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["Zulip": true, "ChatGPT": true])
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            icon = StatusIcon(button: button)
            taps.onWaitingChanged = { [weak self] count in
                guard let self else { return }
                self.icon?.update(count: count, color: self.taps.waitingColor)
            }
        }
        taps.onPreviewChanged = { [weak self] pattern, failed in
            self?.previewStatus.pulseIndex = nil
            self?.previewStatus.playing = pattern
            self?.previewStatus.failed = failed
        }
        menu.delegate = self
        item.menu = menu
        picker.title = "Haptic patterns"
        picker.isReleasedWhenClosed = false
        picker.hidesOnDeactivate = false
        picker.contentViewController = NSHostingController(rootView: PatternPicker(
            previewStatus: previewStatus,
            preview: { [weak self] pattern, color, volume in
                self?.taps.preview(pattern, color: color, volumePercent: volume)
            },
            enqueue: { [weak self] pattern, color, volume in
                self?.taps.enqueue(pattern: pattern, color: color, volumePercent: volume)
            }
        ))

        explorer.title = "Haptics Explorer"
        explorer.isReleasedWhenClosed = false
        explorer.hidesOnDeactivate = false
        explorer.contentViewController = NSHostingController(rootView: HapticsExplorer(
            previewStatus: previewStatus,
            preview: { [weak self] pattern, volume in
                self?.taps.preview(pattern, color: .blue, volumePercent: volume)
            },
            enqueue: { [weak self] pattern, volume in
                self?.taps.enqueue(pattern: pattern, color: .blue, volumePercent: volume)
            }
        ))

        DistributedNotificationCenter.default().addObserver(self, selector: #selector(receiveHook(_:)),
            name: Notification.Name("io.github.kai-mana.trackpad-notify.codex-event"), object: nil)

        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, String, Bool)] = [
            (NSWorkspace.willSleepNotification, "sleep", true), (NSWorkspace.didWakeNotification, "sleep", false),
            (NSWorkspace.screensDidSleepNotification, "screen", true), (NSWorkspace.screensDidWakeNotification, "screen", false),
            (NSWorkspace.sessionDidResignActiveNotification, "session", true), (NSWorkspace.sessionDidBecomeActiveNotification, "session", false)
        ]
        for (name, reason, suspend) in events {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if suspend {
                        self.suspended.insert(reason)
                    } else { self.suspended.remove(reason) }
                    self.taps.suspended = !self.suspended.isEmpty
                    if self.taps.suspended { self.contacts.stop() }
                    self.resetWatch()
                }
            })
        }
        if defaults.object(forKey: "loginPreference") == nil {
            setLogin(enabled: true)
        }
        resetWatch()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private var senders: [String] {
        defaults.bool(forKey: "ChatGPT") ? (codex == nil ? ["com.openai.chat", "com.openai.codex"] : ["com.openai.chat"]) : []
    }

    private func resetWatch() {
        zulip.restart(enabled: defaults.bool(forKey: "Zulip") && suspended.isEmpty,
                      file: defaults.url(forKey: "zuliprc")) { [weak self] count in self?.enqueue(count, from: .zulip) }
        codex = nil
        codexRetryAt = 0
        store = nil
        storeIssue = nil
        retryAt = 0
        poll()
    }

    private func poll() {
        guard suspended.isEmpty else { return }
        contacts.start { [weak self] edge in
            self?.taps.contact(edge != 0, baseline: edge == 2)
        }
        pollCodex()
        guard !senders.isEmpty, uptime >= retryAt else { return }
        do {
            if store == nil {
                store = try DeliveryStore(url: DeliveryStore.systemURL, senders: senders)
                log.notice("Connected to the notification store")
            }
            guard let store else { return }
            let deliveries = try store.poll()
            storeIssue = nil
            enqueue(deliveries.count, from: .chatGPT)
        } catch StoreError.busy {
            // A concurrent system write can briefly lock SQLite. Retain the baseline.
        } catch {
            let issue = error as? StoreError ?? .inaccessible
            if issue != storeIssue { log.notice("Notification store unavailable") }
            storeIssue = issue
            store = nil
            retryAt = uptime + 5
        }
    }

    private func pollCodex() {
        guard defaults.bool(forKey: "ChatGPT"), uptime >= codexRetryAt else { return }
        do {
            if codex == nil {
                codex = try CodexEvents()
                store = nil // Filter native Codex banners once direct desktop events are available.
            }
            for event in try codex?.poll() ?? [] {
                switch event {
                case .finished: enqueue(1, from: .chatGPT)
                case .question(let id): enqueue(1, from: .question, request: id)
                case .resolved(let id): taps.resolve(id)
                }
            }
        } catch StoreError.busy {
            return
        } catch {
            if codex != nil { store = nil }
            codex = nil
            codexRetryAt = uptime + 30
        }
    }

    @objc private func receiveHook(_ note: Notification) {
        guard defaults.bool(forKey: "ChatGPT"), let kind = note.userInfo?["event"] as? String else { return }
        let request = note.userInfo?["request"] as? String
        switch kind {
        case "approval": enqueue(1, from: .approval, request: request)
        case "question": enqueue(1, from: .question, request: request)
        case "resolved": if let request { taps.resolve(request) }
        default: break
        }
    }

    private func enqueue(_ count: Int, from source: NotificationSource, request: String? = nil) {
        guard count > 0 else { return }
        let pattern = source.pattern(in: defaults)
        log.notice("Queue event \(source.rawValue, privacy: .public), pattern \(pattern.rawValue, privacy: .public)")
        taps.enqueue(count, pattern: pattern, color: source.color(in: defaults),
                     volumePercent: source.volumeOverride(in: defaults), request: request)
    }

    private static func runTapHelper(_ pattern: HapticPattern, volumePercent: Double?,
                                     onActuation: @escaping @MainActor (CGFloat) -> Void) async -> Bool {
        let task = Process()
        let output = Pipe()
        task.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/TrackpadTap")
        let volume = volumePercent ?? HapticVolume.percent(in: .standard)
        task.arguments = ["--signal-tap", pattern.rawValue, String(volume)]
        task.standardOutput = output
        do { try task.run() }
        catch { return false }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let reader = output.fileHandleForReading
                // Each acceptance byte corresponds to the next pulse in this playback.
                var pulses = pattern.pulses.makeIterator()
                while true {
                    let data = reader.availableData
                    if data.isEmpty { break }
                    for byte in data where byte == 1 {
                        // The built-in medium tap has no authored amplitude.
                        let amplitude = pulses.next()?.amplitude ?? 28
                        let strength = min(1, amplitude / 36 * volume / 100)
                        DispatchQueue.main.async { onActuation(strength) }
                    }
                }
                task.waitUntilExit()
                continuation.resume(returning: task.terminationStatus == 0)
            }
        }
    }

    private func add(_ title: String, _ selector: Selector? = nil, checked: Bool? = nil) {
        let entry = menu.addItem(withTitle: title, action: selector, keyEquivalent: "")
        entry.target = self
        if let checked { entry.state = checked ? .on : .off }
    }

    @objc private func openPatterns() { show(picker) }
    @objc private func openExplorer() { show(explorer) }

    private func show(_ panel: NSPanel) {
        if !panel.isVisible {
            if let view = panel.contentViewController?.view { panel.setContentSize(view.fittingSize) }
            panel.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        if storeIssue == .inaccessible {
            add("Allow Full Disk Access for macOS Banners…", #selector(openAccess))
            menu.addItem(.separator())
        } else if storeIssue == .unsupported {
            add("Unsupported notification database")
            menu.addItem(.separator())
        }
        if let issue = zulip.issue {
            add(issue, issue.hasSuffix("…") ? #selector(chooseCredentials) : nil)
        }
        for source in [NotificationSource.zulip, .chatGPT] {
            add(source.rawValue, #selector(toggleSource(_:)), checked: defaults.bool(forKey: source.rawValue))
        }
        add("Patterns…", #selector(openPatterns))
        add("Haptics Explorer…", #selector(openExplorer))
        menu.addItem(.separator())
        add(taps.failed ? "Retry Trackpad Tap" : "Test Tap", #selector(test))
        if taps.failed { add("Built-in trackpad unavailable") }
        let login = SMAppService.mainApp.status
        if login == .requiresApproval { add("Approve Login Item…", #selector(loginSettings)) }
        else { add("Start at Login", #selector(toggleLogin), checked: login == .enabled) }
        if let loginError { add(loginError) }
        menu.addItem(.separator())
        add("Quit Trackpad Notify", #selector(quit))

    }

    @objc private func chooseCredentials() {
        let picker = NSOpenPanel()
        picker.title = "Choose your zuliprc file"
        picker.showsHiddenFiles = true
        picker.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK, let url = picker.url {
            defaults.set(url, forKey: "zuliprc")
            resetWatch()
        }
    }
    @objc private func toggleSource(_ sender: NSMenuItem) {
        defaults.set(!defaults.bool(forKey: sender.title), forKey: sender.title)
        resetWatch()
    }
    @objc private func test() {
        if taps.failed { taps.retry() }
        else { taps.enqueue() }
    }
    @objc private func openAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
    }
    @objc private func toggleLogin() { setLogin(enabled: SMAppService.mainApp.status != .enabled) }
    @objc private func loginSettings() { SMAppService.openSystemSettingsLoginItems() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func setLogin(enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled && service.status != .enabled && service.status != .requiresApproval { try service.register() }
            if !enabled && service.status == .enabled { try service.unregister() }
            defaults.set(enabled, forKey: "loginPreference")
            log.notice("Login item status: \(service.status.rawValue)")
            loginError = nil
        } catch {
            log.error("Login registration failed with code \((error as NSError).code)")
            loginError = "Login item unavailable"
        }
    }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = MenuApp()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { application.run() }
}
