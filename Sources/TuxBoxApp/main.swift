import AppKit
import ServiceManagement
import TuxBoxCore

extension DriverCoordinator {
    var statusText: String {
        if !running { return L("Driver Stopped") }
        return deviceName ?? connectionError ?? L("Searching for TourBox…")
    }
}

func requestAccessibility() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    if !AXIsProcessTrustedWithOptions(options as CFDictionary) {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = options.configURL.map(ConfigStore.init(configURL:)) ?? ConfigStore()
    private var driver: DriverCoordinator?
    private var editor: ConfigurationWindow?
    private var item: NSStatusItem!
    private var signals = [DispatchSourceSignal]()
    private var resumeAfterSleep = false
    private var startupError: Error?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image =
            NSImage(systemSymbolName: "dial.medium", accessibilityDescription: "TuxBox")
            ?? NSImage(systemSymbolName: "keyboard", accessibilityDescription: "TuxBox")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        installMenuBar()
        start()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        for number in [SIGHUP, SIGINT, SIGTERM] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                if number == SIGHUP { self?.reload() } else { NSApp.terminate(nil) }
            }
            source.resume()
            signals.append(source)
        }
        let login =
            NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if !login && !options.background { showEditor() }
    }

    private func installMenuBar() {
        let bar = NSMenu()
        let app = NSMenu()
        bar.addItem(withTitle: "TuxBox", action: nil, keyEquivalent: "").submenu = app
        app.addItem(withTitle: L("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: L("Quit TuxBox"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu()
        bar.addItem(withTitle: L("Edit"), action: nil, keyEquivalent: "").submenu = edit
        for (title, selector, key) in [
            ("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"),
            ("Select All", "selectAll:", "a")
        ] {
            edit.addItem(withTitle: L(title), action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        NSApp.mainMenu = bar
    }

    @objc private func start() {
        do {
            if driver == nil { driver = try DriverCoordinator(store: store, options: options) }
            if options.verbose {
                driver?.onMappingTriggered = { NSLog("[TuxBox] %@ → %@", $0.inputDescription, $0.action) }
            }
            startupError = nil
            driver?.onChange = { [weak self] in
                self?.editor?.updateStatus()
                self?.item.button?.toolTip = self?.driver?.statusText
            }
            driver?.start()
        } catch {
            startupError = error
            item.button?.toolTip = error.localizedDescription
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        @discardableResult
        func add(_ title: String, _ action: Selector?, symbol: String? = nil, key: String = "") -> NSMenuItem {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            if let symbol { entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            return entry
        }
        add(driver?.statusText ?? startupError?.localizedDescription ?? "TuxBox", nil, symbol: "dial.medium")
        if let driver {
            add(L("Profile") + " · " + driver.activeProfile.displayTitle, nil, symbol: "slider.horizontal.3")
        }
        menu.addItem(.separator())
        add(L("Configuration") + "…", #selector(showEditor), symbol: "gearshape", key: ",")
        if !AXIsProcessTrusted() { add(L("Allow Accessibility…"), #selector(allowAccess), symbol: "lock") }
        add(L("Reload Profiles"), #selector(reload), symbol: "arrow.clockwise")
        add(L("Open configuration folder"), #selector(openFolder), symbol: "folder")
        menu.addItem(.separator())
        if driver?.running == true {
            add(L("Stop"), #selector(stop), symbol: "stop.fill")
            add(L("Restart"), #selector(restart), symbol: "arrow.triangle.2.circlepath")
        } else {
            add(L("Start"), #selector(start), symbol: "play.fill")
        }
        let login = add(L("Launch at login"), #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add(L("Check for updates…"), #selector(checkUpdates))
        add(L("Quit TuxBox"), #selector(quit), key: "q")
    }

    @objc private func checkUpdates() {
        Task { @MainActor in
            let title: String
            var message = ""
            var newer = false
            do {
                let info = try await ReleaseCheck.latest()
                message = info
                newer = ReleaseCheck.isNewer(info, than: ReleaseCheck.version)
                title = newer ? "Update available" : "TuxBox is up to date"
            } catch {
                title = "Could not check for updates"
                message = error.localizedDescription
            }
            NSApp.activate(ignoringOtherApps: true)
            let choice = alert(title, message: message, actions: newer ? ["View release", "Cancel"] : ["OK"]).runModal()
            if newer && choice == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "https://github.com/batkiz/tuxbox-macos/releases/latest")!)
            }
        }
    }

    @objc private func toggleLogin() {
        let login = SMAppService.mainApp
        do {
            if login.status == .enabled {
                try login.unregister()
            } else {
                if login.status != .requiresApproval { try login.register() }
                if login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch { NSApp.presentError(error) }
    }

    @objc private func showEditor() {
        NSApp.activate(ignoringOtherApps: true)
        guard let driver else {
            if let startupError { NSApp.presentError(startupError) }
            return
        }
        if editor == nil { editor = ConfigurationWindow(driver: driver, store: store) }
        editor?.showWindow(nil)
        editor?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func reload() {
        if let editor { editor.reload(); return }
        guard let driver else { start(); return }
        do { try driver.reload() } catch { NSApp.presentError(error) }
    }

    @objc private func allowAccess() { requestAccessibility() }
    @objc private func openFolder() { NSWorkspace.shared.open(store.rootURL) }
    @objc private func stop() { driver?.stop() }
    @objc private func restart() { stop(); reload(); start() }
    @objc private func sleep() { resumeAfterSleep = driver?.running == true; stop() }
    @objc private func wake() { if resumeAfterSleep { start() } }
    @objc private func quit() { NSApp.terminate(nil) }

    func applicationDidBecomeActive(_ notification: Notification) {
        driver?.editing = editor?.window?.isVisible == true
        editor?.updateStatus()
    }

    func applicationDidResignActive(_ notification: Notification) { driver?.editing = false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showEditor()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if editor?.canLeave() == false { return .terminateCancel }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) { driver?.stop() }
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.contains("--version") { print(ReleaseCheck.version); exit(0) }
if arguments.contains("--help") {
    print("TuxBoxApp [--background] [--usb | --ble] [--port /dev/cu.…] [--config /path/config.conf] [-v]")
    exit(0)
}
let options: DriverOptions
do { options = try DriverOptions(arguments: arguments) } catch {
    fputs(error.localizedDescription + "\n", stderr); exit(2)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
