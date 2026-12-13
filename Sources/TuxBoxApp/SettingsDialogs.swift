import AppKit
import TuxBoxCore

func deviceSettings(_ current: DeviceSettings, apply: @escaping (DeviceSettings) throws -> Void) -> SettingsSheet {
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
    let force = NSSwitch()
    force.state = current.forceHaptics ? .on : .off
    let connection = settingsGroup([
        ("Controller layout", layout), ("Connection", mode), ("USB port", port)
    ])
    let behavior = settingsGroup([
        ("Control key", ctrl), ("Modifier delay (ms)", delay), ("Title polling (s)", poll),
        ("Force haptic feedback", force)
    ])
    return SettingsSheet(
        title: "Device settings", symbol: "gearshape",
        info: "Changing layouts preserves mappings for hidden controls.", sections: [connection, behavior]
    ) {
        let path = port.stringValue.trimmingCharacters(in: .whitespaces)
        guard path.isEmpty || path.range(of: #"^/dev/[^/\s]+$"#, options: .regularExpression) != nil else {
            throw SettingsSheet.InvalidValue(
                message: "Enter a port under /dev/ or leave it blank for automatic detection.", field: port)
        }
        guard let ms = Int(delay.stringValue), (0...1000).contains(ms) else {
            throw SettingsSheet.InvalidValue(message: "Enter a modifier delay between 0 and 1000 ms.", field: delay)
        }
        guard let interval = Double(poll.stringValue), (0.2...60).contains(interval) else {
            throw SettingsSheet.InvalidValue(
                message: "Enter a polling interval between 0.2 and 60 seconds.", field: poll)
        }
        var settings = current
        settings.controllerModel = layout.indexOfSelectedItem == 0 ? .elite : .lite
        settings.connection = ConnectionMode.allCases[mode.indexOfSelectedItem]
        settings.usbPort = path.isEmpty ? nil : path
        settings.modifierDelayMS = ms
        settings.windowPollInterval = interval
        settings.controlKey = ControlKey.allCases[ctrl.indexOfSelectedItem]
        settings.forceHaptics = force.state == .on
        try apply(settings)
    }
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
        RunLoop.main.add(timer, forMode: .common)
    }

    deinit { timer?.invalidate() }

    func sheet(
        _ original: Profile, existing: [Profile], create: Bool,
        apply: @escaping (Profile) throws -> Void
    ) -> SettingsSheet {
        let isDefault = !create && original.name == "default"
        let name = NSTextField(string: original.name)
        appID.stringValue = original.appID
        appName.stringValue = original.windowClass
        title.stringValue = original.windowTitle
        let enabled = NSSwitch()
        enabled.state = original.enabled ? .on : .off
        let timeout = NSTextField(string: String(original.doubleClickTimeoutMS))
        let delay = NSTextField(string: original.modifierDelayMS.map(String.init) ?? "")
        delay.placeholderString = L("Inherit")
        let strength = popup(
            ["Off", "Weak", "Strong"],
            selected: HapticStrength.allCases.firstIndex(of: original.haptics.globalStrength)!)
        let speed = popup(
            ["Fast", "Medium", "Slow"], selected: HapticSpeed.allCases.firstIndex(of: original.haptics.globalSpeed)!)
        var sections = [NSView]()
        if !isDefault {
            name.bezelStyle = .roundedBezel
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            name.setContentHuggingPriority(.init(200), for: .horizontal)
            enabled.controlSize = .small
            name.setAccessibilityLabel(L("Name"))
            enabled.setAccessibilityLabel(L("Enabled"))
            sections.append(group([row(label(L("Name")), name, label(L("Enabled")), enabled, spacing: 12)]))
            let matching = settingsGroup([
                ("Application bundle ID", appID), ("Application name", appName),
                ("Window title contains", title), ("", capture)
            ])
            sections.append(section("Window matching", matching))
        }
        func pair(_ left: (String, NSControl), _ right: (String, NSControl)) -> NSView {
            func field(_ item: (String, NSControl)) -> NSView {
                item.1.setAccessibilityLabel(L(item.0))
                return column([caption(L(item.0)), item.1], spacing: 5)
            }
            let columns = row(field(left), field(right), spacing: 20)
            columns.distribution = .fillEqually
            return columns
        }
        timeout.bezelStyle = .roundedBezel
        delay.bezelStyle = .roundedBezel
        sections.append(
            group([
                pair(("Double press (ms)", timeout), ("Modifier delay (ms)", delay)),
                divider(), pair(("Haptic strength", strength), ("Haptic speed", speed))
            ]))
        let dialog = SettingsSheet(
            title: create ? "New Profile" : "Profile settings",
            symbol: "slider.horizontal.3",
            info: isDefault
                ? "Used when no app profile matches."
                : "Any matching rule activates this profile. The first match in alphabetical order wins.",
            sections: sections
        ) { [self] in
            let newName = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ConfigStore.isValidProfileName(newName),
                !existing.contains(where: {
                    (create || $0.name != original.name) && $0.name.lowercased() == newName.lowercased()
                })
            else { throw SettingsSheet.InvalidValue(message: "Choose a unique profile name", field: name) }
            guard let ms = Int(timeout.stringValue), (50...500).contains(ms) else {
                throw SettingsSheet.InvalidValue(
                    message: "Enter a double-press interval between 50 and 500 ms.", field: timeout)
            }
            guard delay.stringValue.isEmpty || (0...1000).contains(Int(delay.stringValue) ?? -1) else {
                throw SettingsSheet.InvalidValue(message: "Enter a modifier delay between 0 and 1000 ms.", field: delay)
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
            try apply(profile)
        }
        if !isDefault { dialog.panel.initialFirstResponder = name }
        return dialog
    }
}
