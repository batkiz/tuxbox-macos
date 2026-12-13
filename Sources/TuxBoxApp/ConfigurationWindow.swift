import AppKit
import TuxBoxCore
import UniformTypeIdentifiers

private final class WindowBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}

final class ConfigurationWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let driver: DriverCoordinator
    private let store: ConfigStore
    private let editor = MappingEditor()
    private let table = NSTableView()
    private let profiles = NSPopUpButton()
    private let diagram = ControllerDiagram()
    private let modelLabel = caption("")
    private let profileTitle = label("", size: 17, weight: .semibold)
    private let match = caption("")
    private let conflict = caption("")
    private let status = label("", size: 12, weight: .medium)
    private let lamp = label("●", size: 14)
    private lazy var saveButton = button("Save", target: self, action: #selector(save))
    private lazy var deleteButton = button("Delete", target: self, action: #selector(deleteProfile))
    private lazy var permission = button(
        "Allow Accessibility…", symbol: "lock", target: self, action: #selector(requestAccess))
    private var original: Profile
    private var controls: [Control] { driver.configuration.device.controllerModel.controls }
    private var dirty: Bool { original != editor.profile }
    private var selecting = false

    init(driver: DriverCoordinator, store: ConfigStore) {
        self.driver = driver
        self.store = store
        original = driver.activeProfile
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1050, height: 650),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.title = "TuxBox"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 990, height: 615)
        window.center()
        window.setFrameAutosaveName("Configuration")
        window.contentView = WindowBackground(frame: window.contentView!.bounds)
        buildLayout(in: window.contentView!)
        editor.onSelect = { [weak self] in self?.select($0) }
        editor.onChange = { [weak self] in self?.updateSelection() }
        driver.onControl = { [weak self] control in
            guard let self, self.window?.isKeyWindow == true, NSApp.modalWindow == nil else { return }
            self.select(control)
        }
        load(original.name)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildLayout(in root: NSView) {
        profiles.target = self
        profiles.action = #selector(switchProfile)
        profiles.widthAnchor.constraint(equalToConstant: 205).isActive = true
        saveButton.keyEquivalent = "s"
        saveButton.keyEquivalentModifierMask = .command
        saveButton.bezelColor = .controlAccentColor
        let toolbar = row(
            caption(L("Profile")), profiles,
            button("New", symbol: "plus", target: self, action: #selector(newProfile)),
            button("Duplicate", target: self, action: #selector(duplicateProfile)),
            deleteButton, spacer(),
            button("Import", symbol: "square.and.arrow.down", target: self, action: #selector(importProfile)),
            button("Export", symbol: "square.and.arrow.up", target: self, action: #selector(exportProfile)),
            button("Device settings", symbol: "gearshape", target: self, action: #selector(settings))
        )
        table.delegate = self
        table.dataSource = self
        table.allowsEmptySelection = false
        table.rowHeight = 22
        table.intercellSpacing = NSSize(width: 5, height: 3)
        table.style = .inset
        for (key, title) in [("control", "Controls"), ("action", "Action")] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key))
            column.title = L(title)
            column.width = key == "control" ? 163 : 112
            column.minWidth = 90
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.widthAnchor.constraint(equalToConstant: 305).isActive = true

        let paper = NSBox()
        paper.boxType = .custom
        paper.cornerRadius = 12
        paper.borderWidth = 0
        paper.fillColor = NSColor(white: 0.975, alpha: 1)
        paper.contentViewMargins = NSSize(width: 6, height: 6)
        paper.contentView = diagram
        paper.heightAnchor.constraint(equalToConstant: 267).isActive = true
        conflict.textColor = .systemOrange
        let hint = NSTextField(
            wrappingLabelWithString: L(
                "Press a control on your TourBox to select it here. Switch to another app to test saved mappings."))
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        let center = column(
            [
                modelLabel, paper, hint, divider(), profileTitle, match, conflict,
                row(
                    button(
                        "Profile settings", symbol: "slider.horizontal.3", target: self, action: #selector(editProfile)),
                    spacer())
            ], spacing: 12)
        center.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let panel = editor.view
        panel.widthAnchor.constraint(equalToConstant: 333).isActive = true
        let bottom = row(
            lamp, status, spacer(), permission,
            button("Reload", target: self, action: #selector(reload)), saveButton)
        let topLine = divider()
        let bottomLine = divider()
        let vertical = NSBox()
        vertical.boxType = .custom
        vertical.fillColor = .separatorColor
        vertical.borderWidth = 0
        for view in [toolbar, topLine, scroll, center, vertical, panel, bottomLine, bottom] {
            root.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        for bar in [toolbar, bottom] {
            bar.heightAnchor.constraint(equalToConstant: 26).isActive = true
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16).isActive = true
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16).isActive = true
        }
        for line in [topLine, bottomLine] {
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
            line.leadingAnchor.constraint(equalTo: root.leadingAnchor).isActive = true
            line.trailingAnchor.constraint(equalTo: root.trailingAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            topLine.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 12),
            bottom.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            bottomLine.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),
            center.leadingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: 20),
            center.topAnchor.constraint(equalTo: topLine.bottomAnchor, constant: 20),
            vertical.leadingAnchor.constraint(equalTo: center.trailingAnchor, constant: 20),
            vertical.widthAnchor.constraint(equalToConstant: 1),
            vertical.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            vertical.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),
            panel.leadingAnchor.constraint(equalTo: vertical.trailingAnchor, constant: 20),
            panel.topAnchor.constraint(equalTo: center.topAnchor),
            panel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20)
        ])
    }

    func numberOfRows(in tableView: NSTableView) -> Int { controls.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let control = controls[row]
        let profile = editor.profile
        if tableColumn?.identifier.rawValue == "control" {
            let field = label(control.title)
            field.toolTip = control.title
            return field
        }
        let isModifier = profile.modifierButtons.contains(control)
        let action = isModifier ? profile.modifierBaseActions[control] : profile.mappings[control]
        var summary = actionLabel(action ?? "none")
        if isModifier { summary = "◆ " + summary }
        if profile.doublePressActions[control] != nil { summary += "  ×2" }
        let field = label(
            summary, size: 12, weight: .medium, color: isModifier ? .controlAccentColor : .secondaryLabelColor)
        field.toolTip = [action, profile.comments[control]].compactMap { $0 }.joined(separator: "\n")
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !selecting, controls.indices.contains(table.selectedRow) else { return }
        select(controls[table.selectedRow])
    }

    private func select(_ control: Control) {
        guard let index = controls.firstIndex(of: control) else { return }
        selecting = true
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
        selecting = false
        editor.select(control)
        updateSelection()
    }

    private func updateSelection() {
        window?.isDocumentEdited = dirty
        saveButton.isEnabled = dirty
        diagram.show(model: editor.model, control: editor.control, modifier: editor.highlightedModifier)
        table.reloadData(forRowIndexes: IndexSet(controls.indices), columnIndexes: IndexSet(integer: 1))
    }

    private func load(_ name: String) {
        let config = driver.configuration
        original = config.profiles.first(where: { $0.name == name }) ?? config.defaultProfile
        profiles.removeAllItems()
        for profile in config.profiles {
            let title = profile.name + (profile.enabled ? "" : " · " + L("Disabled"))
            profiles.menu?.addItem(withTitle: title, action: nil, keyEquivalent: "")
        }
        profiles.selectItem(at: config.profiles.firstIndex(of: original) ?? 0)
        deleteButton.isEnabled = original.name != "default"
        profileTitle.stringValue = original.name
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
        selecting = true
        table.reloadData()
        selecting = false
        select(control)
        updateStatus()
    }

    func updateStatus() {
        status.stringValue = driver.statusText + "   ·   " + driver.activeProfile.name
        status.toolTip = status.stringValue
        lamp.textColor = driver.deviceName == nil ? .secondaryLabelColor : .systemGreen
        permission.isHidden = AXIsProcessTrusted()
    }

    @objc private func requestAccess() { requestAccessibility() }

    func canLeave() -> Bool {
        editor.stopRecording()
        guard dirty else { return true }
        let result = alert("Save changes?", message: original.name, actions: ["Save", "Discard", "Cancel"]).runModal()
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

    @objc private func save() { _ = persist() }

    @objc private func switchProfile() {
        let next = profiles.indexOfSelectedItem
        let list = driver.configuration.profiles
        guard list.indices.contains(next) else { return }
        if canLeave() { load(list[next].name) } else { profiles.selectItem(at: list.firstIndex(of: original) ?? 0) }
    }

    @objc private func newProfile() { configure(Profile(name: ""), create: true) }

    @objc private func duplicateProfile() {
        var copy = editor.profile
        copy.name += " " + L("Copy")
        configure(copy, create: true)
    }

    @objc private func editProfile() { configure(editor.profile, create: false) }

    private func configure(_ profile: Profile, create: Bool) {
        guard canLeave(),
            let result = ProfileDialog().run(
                create ? profile : original,
                existing: driver.configuration.profiles, create: create)
        else { return }
        do { try commit(result, replacing: create ? nil : original.name) } catch { NSApp.presentError(error) }
    }

    @objc private func deleteProfile() {
        guard original.name != "default",
            alert("Delete Profile?", message: original.name, actions: ["Delete", "Cancel"]).runModal()
                == .alertFirstButtonReturn
        else { return }
        do {
            try store.deleteProfile(named: original.name)
            try driver.reload()
            load("default")
        } catch { NSApp.presentError(error) }
    }

    @objc private func importProfile() {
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

    @objc private func exportProfile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "profile") ?? .data]
        panel.nameFieldStringValue = editor.profile.name + ".profile"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.export(editor.profile, to: url) } catch { NSApp.presentError(error) }
    }

    @objc func settings() {
        guard canLeave(), let settings = deviceSettings(driver.configuration.device) else { return }
        do {
            try store.saveDevice(settings)
            try driver.reload()
            load(original.name)
        } catch { NSApp.presentError(error) }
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
