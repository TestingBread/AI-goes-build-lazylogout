import AppKit
import LazyLogoutCore
import ServiceManagement

@main
enum LazyLogoutMac {
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)

        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}

private enum BrowserTarget: CaseIterable {
    case chrome
    case edge

    var name: String {
        switch self {
        case .chrome: return "Google Chrome"
        case .edge: return "Microsoft Edge"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .chrome: return "com.google.Chrome"
        case .edge: return "com.microsoft.edgemac"
        }
    }

    var userDataRelativePath: String {
        switch self {
        case .chrome: return "Library/Application Support/Google/Chrome"
        case .edge: return "Library/Application Support/Microsoft Edge"
        }
    }

    var cacheRelativePath: String {
        switch self {
        case .chrome: return "Library/Caches/Google/Chrome"
        case .edge: return "Library/Caches/Microsoft Edge"
        }
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let cleaner = BrowserDataCleaner()
    private let stateLock = NSLock()
    private var cleanupInProgress = false
    private var lastAutomaticCleanup = Date.distantPast
    private var workspaceObservers: [NSObjectProtocol] = []

    private var statusItem: NSStatusItem?
    private var protectionMenuItem: NSMenuItem?
    private var loginMenuItem: NSMenuItem?

    private let protectionDefaultsKey = "protectionEnabled"

    private var protectionEnabled: Bool {
        UserDefaults.standard.bool(forKey: protectionDefaultsKey)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if UserDefaults.standard.object(forKey: protectionDefaultsKey) == nil {
            UserDefaults.standard.set(true, forKey: protectionDefaultsKey)
        }

        createStatusMenu()
        observeSessionEvents()
        appendLog("LazyLogout started. Protection is \(protectionEnabled ? "ON" : "OFF").")
    }

    private func createStatusMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "lock.shield",
            accessibilityDescription: "LazyLogout"
        )
        item.button?.toolTip = "LazyLogout — browser privacy protection"

        let menu = NSMenu()

        let protection = NSMenuItem(
            title: "Protection: ON",
            action: #selector(toggleProtection),
            keyEquivalent: ""
        )
        protection.target = self
        protectionMenuItem = protection
        menu.addItem(protection)

        menu.addItem(NSMenuItem.separator())

        let clean = NSMenuItem(
            title: "Clear browser data now…",
            action: #selector(confirmManualCleanup),
            keyEquivalent: ""
        )
        clean.target = self
        menu.addItem(clean)

        let login = NSMenuItem(
            title: "Start at login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        login.target = self
        loginMenuItem = login
        menu.addItem(login)

        let log = NSMenuItem(
            title: "Open cleanup log",
            action: #selector(openCleanupLog),
            keyEquivalent: ""
        )
        log.target = self
        menu.addItem(log)

        menu.addItem(NSMenuItem.separator())

        let quit = NSMenuItem(
            title: "Quit LazyLogout",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)

        item.menu = menu
        statusItem = item
        refreshMenuState()
    }

    private func refreshMenuState() {
        protectionMenuItem?.title = protectionEnabled ? "Protection: ON" : "Protection: OFF"
        protectionMenuItem?.state = protectionEnabled ? .on : .off
        let loginEnabled = SMAppService.mainApp.status == .enabled
        loginMenuItem?.state = loginEnabled ? .on : .off
    }

    private func observeSessionEvents() {
        let center = NSWorkspace.shared.notificationCenter

        let sessionObserver = center.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.performAutomaticCleanup(reason: "user session switched out")
        }

        let powerObserver = center.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.performAutomaticCleanup(reason: "logout or power-off requested")
        }

        workspaceObservers = [sessionObserver, powerObserver]
    }

    @objc private func toggleProtection() {
        let newValue = !protectionEnabled
        UserDefaults.standard.set(newValue, forKey: protectionDefaultsKey)
        refreshMenuState()
        appendLog("Protection changed to \(newValue ? "ON" : "OFF").")
    }

    @objc private func confirmManualCleanup() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Clear Chrome and Edge data on this Mac?"
        alert.informativeText = """
        This closes Chrome and Edge and resets their local browser profiles.

        Saved passwords, cookies, signed-in sessions, history, autofill, site storage, extensions and browser profile settings will be removed. Bookmarks are kept.

        Cloud-synced account data is not deleted. Safari is not modified.
        """
        alert.addButton(withTitle: "Clear Browser Data")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let summary = performCleanup(reason: "manual cleanup", automatic: false)
        let resultAlert = NSAlert()
        resultAlert.messageText = "LazyLogout cleanup finished"
        resultAlert.informativeText = summary
        resultAlert.alertStyle = summary.contains("WARNING") ? .warning : .informational
        resultAlert.addButton(withTitle: "OK")
        resultAlert.runModal()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            refreshMenuState()
            appendLog("Login startup setting changed.")
        } catch {
            showMessage(
                title: "Could not change login startup",
                message: "\(error.localizedDescription)\n\nStart at login requires the packaged LazyLogout.app."
            )
        }
    }

    @objc private func openCleanupLog() {
        let url = cleanupLogURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !FileManager.default.fileExists(atPath: url.path) {
            appendLog("Cleanup log created.")
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func performAutomaticCleanup(reason: String) {
        guard protectionEnabled else { return }

        stateLock.lock()
        let tooSoon = Date().timeIntervalSince(lastAutomaticCleanup) < 20
        guard !cleanupInProgress, !tooSoon else {
            stateLock.unlock()
            return
        }
        lastAutomaticCleanup = Date()
        stateLock.unlock()

        _ = performCleanup(reason: reason, automatic: true)
    }

    @discardableResult
    private func performCleanup(reason: String, automatic: Bool) -> String {
        stateLock.lock()
        guard !cleanupInProgress else {
            stateLock.unlock()
            return "A cleanup is already running."
        }
        cleanupInProgress = true
        stateLock.unlock()

        defer {
            stateLock.lock()
            cleanupInProgress = false
            stateLock.unlock()
        }

        let summary = runBrowserCleanup()
        appendLog("\(automatic ? "Automatic" : "Manual") cleanup (\(reason)):\n\(summary)")
        return summary
    }

    private func runBrowserCleanup() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var lines: [String] = []

        for browser in BrowserTarget.allCases {
            guard requestBrowserToQuit(browser) else {
                lines.append("WARNING — \(browser.name): browser did not quit; its profile was not changed.")
                continue
            }

            let userData = home.appendingPathComponent(browser.userDataRelativePath, isDirectory: true)
            let cache = home.appendingPathComponent(browser.cacheRelativePath, isDirectory: true)

            do {
                let result = try cleaner.clean(
                    userDataDirectory: userData,
                    cacheDirectory: cache
                )

                if result.userDataDirectoryFound {
                    lines.append(
                        "\(browser.name): reset \(result.profilesReset) profile(s); kept \(result.bookmarkFilesPreserved) bookmark file(s)."
                    )
                } else {
                    lines.append("\(browser.name): no default local profile directory found.")
                }

                if !result.warnings.isEmpty {
                    lines.append(contentsOf: result.warnings.map { "WARNING — \(browser.name): \($0)" })
                }
            } catch {
                lines.append("WARNING — \(browser.name): \(error.localizedDescription)")
            }
        }

        return lines.joined(separator: "\n")
    }

    private func requestBrowserToQuit(_ browser: BrowserTarget) -> Bool {
        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == browser.bundleIdentifier && !$0.isTerminated
        }
        guard !runningApps.isEmpty else { return true }

        for application in runningApps {
            _ = application.terminate()
        }

        let deadline = ProcessInfo.processInfo.systemUptime + 8
        while ProcessInfo.processInfo.systemUptime < deadline {
            if runningApps.allSatisfy(\.isTerminated) {
                return true
            }
            Thread.sleep(forTimeInterval: 0.15)
        }

        return runningApps.allSatisfy(\.isTerminated)
    }

    private var cleanupLogURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/LazyLogout/cleanup.log")
    }

    private func appendLog(_ message: String) {
        let url = cleanupLogURL
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let timestamp = ISO8601DateFormatter().string(from: Date())
            let line = "[\(timestamp)] \(message)\n"
            let data = Data(line.utf8)

            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: url, options: .atomic)
            }
        } catch {
            NSLog("LazyLogout could not write its cleanup log: %@", error.localizedDescription)
        }
    }

    private func showMessage(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    deinit {
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
}
