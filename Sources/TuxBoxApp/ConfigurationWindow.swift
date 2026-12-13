import AppKit
import TuxBoxCore
import UniformTypeIdentifiers

final class ConfigurationWindow: NSWindowController, NSWindowDelegate {
    private let driver: DriverCoordinator
    private let store: ConfigStore
    private let editor = MappingEditor()
    private let sidebar = ControlSidebar()
    private let split = NSSplitViewController()
    lazy var profileMenu = makeProfileMenu()
    private let profiles = NSPopUpButton()
    private let diagram = ControllerDiagram()
    private let modelLabel = caption("")
    private let match = caption("")
    private let conflict = caption("")
    private let status = label("", size: 12, weight: .medium)
    private let lamp = icon("circle.fill", size: 8)
    lazy var saveButton = button("Save", target: self, action: #selector(save))
    private lazy var permission = button(
        "Allow Accessibility…", symbol: "lock", target: self, action: #selector(requestAccess))
    private var original: Profile
    private var controls: [Control] { driver.configuration.device.controllerModel.controls }
    private var dirty: Bool { original != editor.profile }

    init(driver: DriverCoordinator, store: ConfigStore) {
        self.driver = driver
        self.store = store
        original = driver.activeProfile
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1110, height: 712),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.title = "TuxBox"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 920, height: 564)
        buildLayout(in: window)
        installToolbar(in: window)
        window.setContentSize(NSSize(width: 1110, height: 712))
        split.splitView.setPosition(255, ofDividerAt: 0)
        split.splitView.setPosition(750, ofDividerAt: 1)
        window.center()
        window.setFrameAutosaveName("TuxBoxMappings")
        sidebar.onSelect = { [weak self] in self?.select($0) }
        diagram.onSelect = { [weak self] in self?.select($0) }
        editor.onSelect = { [weak self] in self?.select($0) }
        editor.onChange = { [weak self] in self?.updateSelection() }
        driver.onControl = { [weak self] control in
            guard let self, self.window?.isKeyWindow == true, self.window?.attachedSheet == nil,
                NSApp.modalWindow == nil
            else { return }
            self.select(control)
        }
        load(original.name)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildLayout(in window: NSWindow) {
        profiles.target = self
        profiles.action = #selector(switchProfile)
        profiles.font = .systemFont(ofSize: 22, weight: .semibold)
        profiles.controlSize = .large
        profiles.isBordered = false
        profiles.setAccessibilityLabel(L("Profile"))
        profiles.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        saveButton.keyEquivalent = "s"
        saveButton.keyEquivalentModifierMask = .command
        saveButton.toolTip = L("Save") + " (⌘S)"
        saveButton.bezelColor = .controlAccentColor
        conflict.textColor = .systemOrange
        match.alignment = .center
        conflict.alignment = .center

        let primary = NSViewController()
        primary.view = makeCanvas()
        let inspector = NSViewController()
        inspector.view = makeInspector()
        let list = NSSplitViewItem(sidebarWithViewController: sidebar)
        list.minimumThickness = 236
        list.maximumThickness = 365
        list.preferredThicknessFraction = 0.235
        list.canCollapse = true
        list.holdingPriority = .init(260)
        let canvas = NSSplitViewItem(viewController: primary)
        canvas.minimumThickness = 320
        let detail = NSSplitViewItem(viewController: inspector)
        detail.minimumThickness = 344
        detail.maximumThickness = 435
        detail.preferredThicknessFraction = 0.32
        detail.holdingPriority = .init(265)
        split.splitView.isVertical = true
        split.splitView.dividerStyle = .thin
        split.splitViewItems = [list, canvas, detail]
        window.contentViewController = split
    }

    private func makeCanvas() -> NSView {
        let canvas = Surface(.windowBackgroundColor)
        let pencil = iconButton(
            "slider.horizontal.3", title: "Profile settings", target: self, action: #selector(editProfile))
        let header = column([match, conflict], spacing: 4)
        let name = row(profiles, pencil)
        let instruction = hint("Click a control or press it on your TourBox.")
        instruction.alignment = .center
        let defaultInstruction = instruction.stringValue
        diagram.onHover = { [weak instruction] control in
            instruction?.stringValue = control?.title ?? defaultInstruction
            instruction?.textColor = control == nil ? .secondaryLabelColor : .controlAccentColor
        }
        modelLabel.alignment = .center
        let footer = row(lamp, status, spacer(), permission)
        permission.controlSize = .small
        let line = Surface(.separatorColor)
        line.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        let guide = column([modelLabel, instruction], spacing: 6)
        for view in [name, header, diagram, guide, line, footer] {
            canvas.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        let safe = canvas.safeAreaLayoutGuide
        for view in [header, guide, line, footer] {
            view.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 22).isActive = true
            view.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -22).isActive = true
        }
        NSLayoutConstraint.activate([
            name.topAnchor.constraint(equalTo: safe.topAnchor, constant: 26),
            name.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            name.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -44),
            header.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 6),
            diagram.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            diagram.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            diagram.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 14),
            diagram.bottomAnchor.constraint(equalTo: guide.topAnchor, constant: -12),
            guide.bottomAnchor.constraint(equalTo: line.topAnchor, constant: -28),
            line.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -14),
            footer.heightAnchor.constraint(equalToConstant: 22),
            footer.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -14)
        ])
        return canvas
    }

    private func makeInspector() -> NSView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let content = FlippedView()
        scroll.documentView = content
        content.translatesAutoresizingMaskIntoConstraints = false
        content.embed(editor.view, x: 20, y: 24)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        return scroll
    }

    private func select(_ control: Control) {
        guard controls.contains(control) else { return }
        sidebar.select(control)
        editor.select(control)
        updateSelection()
    }

    private func updateSelection() {
        window?.isDocumentEdited = dirty
        saveButton.isEnabled = dirty
        diagram.show(model: editor.model, control: editor.control, modifier: editor.highlightedModifier)
        sidebar.update(editor.profile)
    }

    private func load(_ name: String) {
        let config = driver.configuration
        original = config.profiles.first(where: { $0.name == name }) ?? config.defaultProfile
        profiles.removeAllItems()
        for profile in config.profiles {
            let title = profile.displayTitle + (profile.enabled ? "" : " · " + L("Disabled"))
            profiles.menu?.addItem(withTitle: title, action: nil, keyEquivalent: "")
        }
        profiles.selectItem(at: config.profiles.firstIndex(of: original) ?? 0)
        profileMenu.items.first { $0.action == #selector(deleteProfile) }?.isEnabled = original.name != "default"
        profiles.invalidateIntrinsicContentSize()
        let rules = [original.appID, original.windowClass, original.windowTitle].filter { !$0.isEmpty }.joined(
            separator: " · ")
        match.stringValue =
            original.name == "default"
            ? L("Used when no app profile matches.") : (rules.isEmpty ? L("No window rules") : rules)
        match.toolTip = rules
        let conflicts = config.conflicts(with: original)
        conflict.stringValue = "⚠︎ " + L("Also matches") + "  " + conflicts.joined(separator: ", ")
        conflict.toolTip = conflict.stringValue
        conflict.isHidden = conflicts.isEmpty
        modelLabel.stringValue =
            config.device.controllerModel == .lite ? "TourBox Lite" : "TourBox Elite / Elite Plus / Neo"
        let control = controls.contains(editor.control) ? editor.control : controls[0]
        editor.load(original, model: config.device.controllerModel, control: control)
        sidebar.load(original, model: config.device.controllerModel)
        sidebar.select(control)
        updateSelection()
        updateStatus()
    }

    func updateStatus() {
        status.stringValue = driver.statusText
        status.toolTip = driver.statusText + " · " + driver.activeProfile.displayTitle
        lamp.contentTintColor =
            driver.connectionError != nil
            ? .systemOrange : (driver.deviceName == nil ? .secondaryLabelColor : .systemGreen)
        permission.isHidden = AXIsProcessTrusted()
    }

    @objc func requestAccess() { requestAccessibility() }

    func canLeave() -> Bool {
        guard window?.attachedSheet == nil else { return false }
        editor.stopRecording()
        guard dirty else { return true }
        let result = alert("Save changes?", message: original.displayTitle, actions: ["Save", "Discard", "Cancel"])
            .runModal()
        if result == .alertFirstButtonReturn { return persist() }
        if result == .alertSecondButtonReturn { load(original.name); return true }
        return false
    }

    private func commit(_ profile: Profile, replacing original: String? = nil) throws {
        try store.save(profile, replacing: original)
        try driver.reload()
        load(profile.name)
    }

    private func persist() -> Bool {
        let profile = editor.profile
        let values =
            Array(profile.mappings.values) + Array(profile.doublePressActions.values)
            + Array(profile.modifierBaseActions.values) + Array(profile.modifierMappings.values)
        if let invalid = values.first(where: { $0 != "none" && ActionParser.parse($0).isEmpty }) {
            alert("Unknown key", message: invalid, actions: ["OK"]).runModal()
            return false
        }
        do { try commit(profile); return true } catch { NSApp.presentError(error); return false }
    }

    @objc func save() { _ = persist() }

    @objc func switchProfile() {
        let next = profiles.indexOfSelectedItem
        let list = driver.configuration.profiles
        guard list.indices.contains(next) else { return }
        if canLeave() { load(list[next].name) } else { profiles.selectItem(at: list.firstIndex(of: original) ?? 0) }
    }

    @objc func newProfile() { configure(Profile(name: ""), create: true) }

    @objc func duplicateProfile() {
        var copy = editor.profile
        copy.name += " " + L("Copy")
        configure(copy, create: true)
    }

    @objc func editProfile() { configure(editor.profile, create: false) }

    private func configure(_ profile: Profile, create: Bool) {
        guard let window, canLeave() else { return }
        let replacing = create ? nil : original.name
        let dialog = ProfileDialog().sheet(
            create ? profile : original, existing: driver.configuration.profiles, create: create
        ) { [weak self] result in
            try self?.commit(result, replacing: replacing)
        }
        dialog.present(in: window)
    }

    @objc func deleteProfile() {
        guard original.name != "default",
            alert("Delete Profile?", message: original.displayTitle, actions: ["Delete", "Cancel"]).runModal()
                == .alertFirstButtonReturn
        else { return }
        do {
            try store.deleteProfile(named: original.name)
            try driver.reload()
            load("default")
        } catch { NSApp.presentError(error) }
    }

    @objc func importProfile() {
        guard canLeave() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "profile") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            var imported = try store.readProfile(from: url)
            if let match = driver.configuration.profiles.first(where: {
                $0.name.lowercased() == imported.name.lowercased()
            }) {
                let choice = alert(
                    "Profile already exists", message: match.name, actions: ["Rename", "Replace", "Cancel"]
                ).runModal()
                if choice == .alertFirstButtonReturn {
                    configure(imported, create: true)
                    return
                }
                guard choice == .alertSecondButtonReturn else { return }
                imported.name = match.name
            }
            try commit(imported)
        } catch { NSApp.presentError(error) }
    }

    @objc func exportProfile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "profile") ?? .data]
        panel.nameFieldStringValue = editor.profile.name + ".profile"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.export(editor.profile, to: url) } catch { NSApp.presentError(error) }
    }

    @objc func settings() {
        guard let window, canLeave() else { return }
        let dialog = deviceSettings(driver.configuration.device) { [weak self] settings in
            guard let self else { return }
            try self.store.saveDevice(settings)
            try self.driver.reload()
            self.load(self.original.name)
        }
        dialog.present(in: window)
    }

    @objc func reload() {
        guard canLeave() else { return }
        do {
            try driver.reload()
            load(original.name)
        } catch { NSApp.presentError(error) }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { canLeave() }
    func windowDidBecomeKey(_ notification: Notification) { driver.editing = true; updateStatus() }
    func windowDidResignKey(_ notification: Notification) { editor.stopRecording() }
    func windowWillClose(_ notification: Notification) { driver.editing = false }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
