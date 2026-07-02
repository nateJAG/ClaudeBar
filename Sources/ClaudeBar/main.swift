import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var planTimer: Timer?
    private var costTimer: Timer?

    private var planUsage: PlanUsage?
    private var planError: FetchError?
    private var monthSpend: Double?
    private var costError: FetchError?
    private var lastUpdated: Date?

    private var tokenRefreshInFlight = false
    private var tokenRefreshFailed = false
    private var lastTokenRefreshAttempt: Date?

    // Polling cadence — gentle on the OAuth endpoint (it rate-limits hard).
    private let planInterval: TimeInterval = 120
    private let costInterval: TimeInterval = 30 * 60

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "Claude …"
        // One persistent menu, rebuilt on open via NSMenuDelegate. Never swap
        // statusItem.menu after this — replacing it while it's open orphans the
        // visible menu and makes every item unclickable.
        menu.delegate = self
        menu.autoenablesItems = false
        rebuildMenuItems()
        statusItem.menu = menu

        refreshPlan()
        refreshCost()

        planTimer = Timer.scheduledTimer(withTimeInterval: planInterval, repeats: true) { [weak self] _ in
            self?.refreshPlan()
        }
        costTimer = Timer.scheduledTimer(withTimeInterval: costInterval, repeats: true) { [weak self] _ in
            self?.refreshCost()
        }
        // Keep timers firing while the menu is open.
        if let t = planTimer { RunLoop.main.add(t, forMode: .common) }
        if let t = costTimer { RunLoop.main.add(t, forMode: .common) }
    }

    // MARK: Refresh

    private func refreshPlan() {
        Fetchers.planUsage { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let usage):
                    self.planUsage = usage
                    self.planError = nil
                    self.tokenRefreshFailed = false
                    self.lastUpdated = Date()
                case .failure(let err):
                    self.planError = err
                    if case .tokenExpired = err { self.autoRefreshToken() }
                }
                self.render()
            }
        }
    }

    // MARK: Token auto-refresh
    // The Keychain token goes stale ~8 h after the last CLI use. Instead of
    // asking the user to open a terminal, run the CLI ourselves once — it
    // refreshes the token it owns and writes it back to the Keychain.

    private func autoRefreshToken() {
        guard !tokenRefreshInFlight else { return }
        // Cooldown so a refresh that doesn't help can't loop API calls.
        if let last = lastTokenRefreshAttempt, Date().timeIntervalSince(last) < 10 * 60 { return }
        tokenRefreshInFlight = true
        lastTokenRefreshAttempt = Date()

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let ok = Self.runClaudeCLIOnce()
            DispatchQueue.main.async {
                guard let self else { return }
                self.tokenRefreshInFlight = false
                self.tokenRefreshFailed = !ok
                if ok {
                    Credentials.invalidateOAuthCache()
                    self.refreshPlan()
                } else {
                    self.render()
                }
            }
        }
    }

    private static func runClaudeCLIOnce() -> Bool {
        // GUI apps don't get the shell's PATH — check known install spots,
        // then fall back to a login shell.
        let home = NSHomeDirectory()
        let candidates = [
            "\(home)/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        let proc = Process()
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            proc.executableURL = URL(fileURLWithPath: path)
            proc.arguments = ["-p", "ok", "--model", "haiku"]
        } else {
            proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
            proc.arguments = ["-lc", "claude -p ok --model haiku"]
        }
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return false }

        // Watchdog: don't let a hung CLI wedge the refresh forever.
        DispatchQueue.global().asyncAfter(deadline: .now() + 120) {
            if proc.isRunning { proc.terminate() }
        }
        proc.waitUntilExit()
        return proc.terminationStatus == 0
    }

    private func refreshCost() {
        guard Credentials.adminKey() != nil else {
            monthSpend = nil
            costError = nil
            DispatchQueue.main.async { self.render() }
            return
        }
        Fetchers.monthToDateSpend { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let total):
                    self.monthSpend = total
                    self.costError = nil
                case .failure(let err):
                    self.costError = err
                }
                self.render()
            }
        }
    }

    // MARK: Rendering

    private func render() {
        statusItem.button?.title = barTitle()
        rebuildMenuItems()
    }

    // Rebuild just before the menu opens so its contents are always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenuItems()
    }

    private func barTitle() -> String {
        if let u = planUsage {
            var parts: [String] = []
            if let s = u.fiveHour?.utilization { parts.append("5h \(Int(s.rounded()))%") }
            if let w = u.sevenDay?.utilization { parts.append("7d \(Int(w.rounded()))%") }
            if parts.isEmpty { parts.append("Claude") }
            return parts.joined(separator: " · ")
        }
        if planError != nil { return "Claude ⚠︎" }
        return "Claude …"
    }

    private func rebuildMenuItems() {
        menu.removeAllItems()

        func info(_ title: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        // --- App name header ---
        let header = NSMenuItem(title: "ClaudeBar", action: nil, keyEquivalent: "")
        header.isEnabled = false
        header.attributedTitle = NSAttributedString(
            string: "ClaudeBar",
            attributes: [
                .font: NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        menu.addItem(header)
        menu.addItem(.separator())

        // --- Plan limits ---
        if let u = planUsage {
            info(line("Session (5 hr)", u.fiveHour))
            info(line("Week — all models", u.sevenDay))
            if let opus = u.sevenDayOpus, opus.utilization != nil {
                info(line("Week — Opus", opus))
            }
            if let sonnet = u.sevenDaySonnet, sonnet.utilization != nil {
                info(line("Week — Sonnet", sonnet))
            }
            if let extra = u.extraUsage, extra.isEnabled == true {
                let used = extra.usedCredits.map { String(format: "$%.2f", $0) } ?? "—"
                let cap = extra.monthlyLimit.map { String(format: "$%.2f", $0) } ?? "no cap"
                info("Extra usage: \(used) / \(cap)")
            }
        } else if let err = planError {
            if case .tokenExpired = err, tokenRefreshInFlight {
                info("Plan limits: token expired — refreshing automatically…")
            } else if case .tokenExpired = err, tokenRefreshFailed {
                info("Plan limits: auto-refresh failed — run `claude` in Terminal")
            } else {
                info("Plan limits: \(err.description)")
            }
        } else {
            info("Plan limits: loading…")
        }

        menu.addItem(.separator())

        // --- API spend ---
        if Credentials.adminKey() == nil {
            info("API spend: no Admin key set")
        } else if let spend = monthSpend {
            info(String(format: "API spend (month-to-date): $%.2f", spend))
        } else if let err = costError {
            info("API spend: \(err.description)")
        } else {
            info("API spend: loading…")
        }

        menu.addItem(.separator())

        if let ts = lastUpdated {
            let f = DateFormatter()
            f.dateFormat = "h:mm a"
            info("Updated \(f.string(from: ts))")
        }

        let refresh = NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)

        let setKey = NSMenuItem(title: "Set Admin API Key…", action: #selector(promptAdminKey), keyEquivalent: "")
        setKey.target = self
        menu.addItem(setKey)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit ClaudeBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
    }

    private func line(_ label: String, _ window: UsageWindow?) -> String {
        guard let w = window, let pct = w.utilization else { return "\(label): —" }
        var s = "\(label): \(Int(pct.rounded()))%"
        if let reset = w.resetsAt {
            s += "  (resets \(resetString(reset)))"
        }
        return s
    }

    private func resetString(_ date: Date) -> String {
        let f = DateFormatter()
        if Calendar.current.isDateInToday(date) {
            f.dateFormat = "h:mm a"
        } else {
            f.dateFormat = "EEE h:mm a"
        }
        return f.string(from: date)
    }

    // MARK: Actions

    @objc private func refreshNow() {
        refreshPlan()
        refreshCost()
    }

    @objc private func promptAdminKey() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Anthropic Admin API Key"
        alert.informativeText = "Paste an sk-ant-admin-… key (Console → Settings → API Keys). Stored in your macOS Keychain. Leave blank to remove."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "sk-ant-admin-…"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        if alert.runModal() == .alertFirstButtonReturn {
            Credentials.saveAdminKey(field.stringValue)
            monthSpend = nil
            costError = nil
            refreshCost()
        }
    }
}

// MARK: - Entry point

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // no Dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
