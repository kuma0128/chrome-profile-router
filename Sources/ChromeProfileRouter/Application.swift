import AppKit
import OSLog
import RouterCore

@MainActor
final class RouterDelegate: NSObject, NSApplicationDelegate {
    private let store: ConfigurationStore
    private let initialURLs: [URL]
    private let logger = Logger(subsystem: "local.ChromeProfileRouter", category: "routing")
    private let forwarder = ChromeForwarder()
    private var pendingLaunches = 0
    private var shutdownTimer: Timer?
    private var managementRequested = false
    private var updates: UpdateController?
    private var management: ManagementWindow?
    private var terminationRequested = false
    private(set) var failed = false

    init(store: ConfigurationStore, initialURLs: [URL]) {
        self.store = store
        self.initialURLs = initialURLs
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if initialURLs.isEmpty {
            // A Finder launch also prepares settings, even without a URL to route.
            do { _ = try store.fileURL } catch { report(error) }
            let updates = UpdateController()
            self.updates = updates
            updates.onStateChange = { [weak self] in self?.scheduleExit() }
            updates.onReminder = { [weak self] version in
                guard let self else { return }
                // Automatic checks only update an already-created management window.
                self.management?.showAvailableVersion(version)
                self.scheduleExit()
            }
            updates.start()
            if managementRequested { showManagement() }
        } else {
            open(initialURLs)
        }
        scheduleExit()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        open(urls)
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        // AppKit sends this for a direct launch, but not for a URL or HTML file.
        // It can arrive before applicationDidFinishLaunching initializes updates.
        managementRequested = initialURLs.isEmpty
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showManagement()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard pendingLaunches > 0 else { return .terminateNow }
        // Sparkle also uses normal app termination to install an update.
        // Finish forwarding URLs before allowing either an update or Quit to proceed.
        terminationRequested = true
        shutdownTimer?.invalidate()
        return .terminateLater
    }

    private func showManagement() {
        guard let updates else { return }
        shutdownTimer?.invalidate()
        if management == nil {
            management = ManagementWindow(store: store, updates: updates)
            management?.onClose = { [weak self] in
                guard let self else { return }
                self.updates?.managementIsVisible = false
                NSApp.setActivationPolicy(.accessory)
                self.scheduleExit()
            }
        }
        updates.managementIsVisible = true
        installMenu()
        management?.present(availableVersion: updates.availableVersion)
    }

    private func installMenu() {
        guard NSApp.mainMenu == nil else { return }
        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: String(localized: "Quit Chrome Profile Router"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        menu.addItem(applicationItem)
        NSApp.mainMenu = menu
    }

    private func open(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        shutdownTimer?.invalidate()
        do {
            let configuration = try store.load()
            // Validate the entire batch before opening any of its URLs.
            let plans = try urls.map { try configuration.plan(for: $0) }
            // Use only Google-signed Chrome. Forward through the running browser's own bundle,
            // which can differ from the copy Launch Services prefers.
            let runningChrome = ChromeApplication.running()
            guard let chromeURL = runningChrome?.bundleURL ?? ChromeApplication.installed() else {
                throw RoutingError.invalidConfiguration(String(localized: "Google Chrome could not be found."))
            }
            let batches = LaunchBatch.grouping(plans)
            pendingLaunches += batches.count
            for batch in batches {
                for plan in batch.plans {
                    // The hash keeps visited hosts out of the system log. Equal hosts share a hash
                    // within one launch, but not across launches.
                    logger.info("host=\(plan.host, privacy: .private(mask: .hash)) profile=\(plan.profileDirectory, privacy: .public)")
                }
                if let runningChrome, !runningChrome.isTerminated,
                   let executableURL = Bundle(url: chromeURL)?.executableURL {
                    // Bypass Launch Services for the short-lived forwarding process.
                    forwarder.open(executableURL: executableURL, arguments: batch.arguments,
                                   browser: runningChrome) { result in
                        switch result {
                        case .success(let browser): self.completeLaunch(browser: browser, error: nil)
                        case .failure(let error): self.completeLaunch(browser: nil, error: error)
                        }
                    }
                    continue
                }
                let options = NSWorkspace.OpenConfiguration()
                // A new launch delivers the arguments even when Chrome is already running.
                // Chrome then forwards the request to its existing browser process.
                options.createsNewApplicationInstance = true
                // Only the first browser process owns windows. A forwarding process
                // must not take focus and then return it to the source app on exit.
                options.activates = runningChrome?.isTerminated != false
                options.arguments = batch.arguments
                Task { @MainActor in
                    do {
                        // The callback API runs off-main. The async API resumes on our actor.
                        let application = try await NSWorkspace.shared.openApplication(at: chromeURL,
                                                                                      configuration: options)
                        let browser = runningChrome.flatMap { $0.isTerminated ? nil : $0 } ?? application
                        self.completeLaunch(browser: browser, error: nil)
                    } catch {
                        self.completeLaunch(browser: nil, error: error)
                    }
                }
            }
        } catch {
            report(error)
        }
        scheduleExit()
    }

    private func completeLaunch(browser: NSRunningApplication?, error: Error?) {
        if let error {
            report(error)
        } else if let browser, !browser.isTerminated {
            if #available(macOS 14, *) {
                NSApp.yieldActivation(to: browser)
                browser.activate(from: .current, options: [])
            } else {
                browser.activate(options: [.activateIgnoringOtherApps])
            }
        }
        pendingLaunches -= 1
        if terminationRequested, pendingLaunches == 0 {
            NSApp.reply(toApplicationShouldTerminate: true)
            return
        }
        scheduleExit()
    }

    private func report(_ error: Error) {
        failed = true
        logger.error("Routing failed: \(error.localizedDescription, privacy: .private)")
        if !initialURLs.isEmpty {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Could Not Open Links")
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: String(localized: "Close"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func scheduleExit() {
        shutdownTimer?.invalidate()
        guard pendingLaunches == 0, !terminationRequested else { return }
        // CLI input is complete; it does not need to wait for URL Apple Events.
        if !initialURLs.isEmpty {
            stop()
            return
        }
        guard updates?.managementIsVisible != true else { return }
        // Allow Launch Services to deliver the initial URL event and closely spaced clicks.
        shutdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.pendingLaunches == 0 else { return }
                guard self.updates?.managementIsVisible != true else { return }
                // A background reminder needs no window or installation. Finish the
                // URL handoff, then leave it for the next explicit management launch.
                guard self.updates?.isBusy != true || self.updates?.hasPendingReminder == true else { return }
                self.stop()
            }
        }
    }

    private func stop() {
        NSApp.stop(nil)
        // Wake the event loop so stop() also works when no window is present.
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(event, atStart: true)
        }
    }
}

@main
struct ChromeProfileRouter {
    @MainActor
    static func main() {
        do {
            let options = try CommandLineOptions(arguments: Array(CommandLine.arguments.dropFirst()))
            let store = ConfigurationStore(overrideURL: options.configURL)
            switch options.mode {
            case .help:
                print(CommandLineOptions.help)
            case .check:
                _ = try store.load()
                print(String(localized: "Settings are valid: \(try store.fileURL.path)"))
            case .resolve:
                let configuration = try store.load()
                let plans = try options.urls.map { try configuration.plan(for: $0) }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                FileHandle.standardOutput.write(try encoder.encode(plans))
                print()
            case .receive, .open:
                let application = NSApplication.shared
                application.setActivationPolicy(.accessory)
                let delegate = RouterDelegate(store: store, initialURLs: options.urls)
                application.delegate = delegate
                withExtendedLifetime(delegate) { application.run() }
                if delegate.failed { exit(1) }
            }
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
