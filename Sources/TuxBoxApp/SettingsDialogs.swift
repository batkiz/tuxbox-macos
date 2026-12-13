import AppKit
import TuxBoxCore

func deviceSettings(_ current: DeviceSettings) -> DeviceSettings? {
    let layout = popup(["Elite / Elite Plus / Neo", "Lite"], selected: current.controllerModel == .elite ? 0 : 1)
    let mode = popup(
        ["Automatic", "USB", "Bluetooth LE"], selected: ConnectionMode.allCases.firstIndex(of: current.connection)!)
    let port = NSTextField(string: current.usbPort ?? "")
    port.placeholderString = L("Automatic")
    let delay = NSTextField(string: String(current.modifierDelayMS))
    let poll = NSTextField(string: String(current.windowPollInterval))
    let ctrl = popup(
        ["Left Control", "Right Control", "Caps Lock"],
        selected: ControlKey.allCases.firstIndex(of: current.controlKey)!)
    let force = NSButton(checkboxWithTitle: L("Force haptic feedback"), target: nil, action: nil)
    force.state = current.forceHaptics ? .on : .off
    let grid = form([
        ("Controller layout", layout), ("Connection", mode), ("USB port", port),
        ("Control key", ctrl), ("Modifier delay (ms)", delay), ("Title polling (s)", poll), ("", force)
    ])
    let dialog = alert(
        "Device settings", message: L("Changing layouts preserves mappings for hidden controls."),
        actions: ["Save", "Cancel"], accessory: grid)
    while dialog.runModal() == .alertFirstButtonReturn {
        let path = port.stringValue.trimmingCharacters(in: .whitespaces)
        guard let ms = Int(delay.stringValue), (0...1000).contains(ms),
            let interval = Double(poll.stringValue), (0.2...60).contains(interval),
            path.isEmpty || path.range(of: #"^/dev/[^/\s]+$"#, options: .regularExpression) != nil
        else {
            dialog.informativeText = L("Use a /dev/ port, 0–1000 ms delay and a 0.2–60 s polling interval.")
            continue
        }
        var settings = current
        settings.controllerModel = layout.indexOfSelectedItem == 0 ? .elite : .lite
        settings.connection = ConnectionMode.allCases[mode.indexOfSelectedItem]
        settings.usbPort = path.isEmpty ? nil : path
        settings.modifierDelayMS = ms
        settings.windowPollInterval = interval
        settings.controlKey = ControlKey.allCases[ctrl.indexOfSelectedItem]
        settings.forceHaptics = force.state == .on
        return settings
    }
    return nil
}

final class ProfileDialog: NSObject {
    private let appID = NSTextField()
    private let appName = NSTextField()
    private let title = NSTextField()
    private var timer: Timer?
    private lazy var capture = button(
        "Capture window in 3 s", symbol: "scope", target: self, action: #selector(captureWindow))

    @objc private func captureWindow() {
        capture.isEnabled = false
        capture.title = L("Switch to the target app…")
        let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in
            guard let self else { return }
            let info = DriverCoordinator.captureWindow()
            if info.appID != Bundle.main.bundleIdentifier && !info.appName.isEmpty {
                self.appID.stringValue = info.appID
                self.appName.stringValue = info.appName
                self.title.stringValue = info.title
                self.title.toolTip = info.title
            }
            self.capture.isEnabled = true
            self.capture.title = L("Capture window in 3 s")
            NSApp.activate(ignoringOtherApps: true)
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .modalPanel)
    }

    func run(_ original: Profile, existing: [Profile], create: Bool = false) -> Profile? {
        defer { timer?.invalidate() }
        let isDefault = !create && original.name == "default"
        let name = NSTextField(string: original.name)
        appID.stringValue = original.appID
        appName.stringValue = original.windowClass
        title.stringValue = original.windowTitle
        let enabled = NSButton(checkboxWithTitle: L("Enabled"), target: nil, action: nil)
        enabled.state = original.enabled ? .on : .off
        let timeout = NSTextField(string: String(original.doubleClickTimeoutMS))
        let delay = NSTextField(string: original.modifierDelayMS.map(String.init) ?? "")
        delay.placeholderString = L("Inherit")
        let strength = popup(
            ["Off", "Weak", "Strong"],
            selected: HapticStrength.allCases.firstIndex(of: original.haptics.globalStrength)!)
        let speed = popup(
            ["Fast", "Medium", "Slow"], selected: HapticSpeed.allCases.firstIndex(of: original.haptics.globalSpeed)!)
        var rows: [(String, NSView)] = []
        if !isDefault {
            rows += [
                ("Name", name), ("", enabled), ("Application bundle ID", appID), ("Application name", appName),
                ("Window title contains", title), ("", capture)
            ]
        }
        rows += [
            ("Double press (ms)", timeout), ("Modifier delay (ms)", delay),
            ("Strength", strength), ("Speed", speed)
        ]
        let grid = form(rows)
        let dialog = alert(
            create ? "New Profile" : "Profile settings",
            message: L(
                isDefault
                    ? "Used when no app profile matches."
                    : "Any matching rule activates this profile. The first match in alphabetical order wins."),
            actions: ["Save", "Cancel"], accessory: grid)
        if !isDefault { dialog.window.initialFirstResponder = name }
        while dialog.runModal() == .alertFirstButtonReturn {
            let newName = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ConfigStore.isValidProfileName(newName),
                !existing.contains(where: {
                    (create || $0.name != original.name) && $0.name.lowercased() == newName.lowercased()
                })
            else { dialog.informativeText = L("Choose a unique profile name"); continue }
            guard let ms = Int(timeout.stringValue), (50...500).contains(ms),
                delay.stringValue.isEmpty || (0...1000).contains(Int(delay.stringValue) ?? -1)
            else {
                dialog.informativeText = L("Use a 50–500 ms double press window and 0–1000 ms delay.")
                continue
            }
            var profile = original
            profile.name = newName
            profile.enabled = isDefault || enabled.state == .on
            profile.appID = appID.stringValue
            profile.windowClass = appName.stringValue
            profile.windowTitle = title.stringValue
            profile.doubleClickTimeoutMS = ms
            profile.modifierDelayMS = Int(delay.stringValue)
            profile.haptics.globalStrength = HapticStrength.allCases[strength.indexOfSelectedItem]
            profile.haptics.globalSpeed = HapticSpeed.allCases[speed.indexOfSelectedItem]
            return profile
        }
        return nil
    }
}
