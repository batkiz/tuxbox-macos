import AppKit
import Testing
import TuxBoxCore

@testable import TuxBoxApp

@MainActor
@Test func editorRendersBothControllerLayouts() throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    let driver = try DriverCoordinator(store: store)
    let editor = ConfigurationWindow(driver: driver, store: store)
    let window = try #require(editor.window)
    let content = try #require(window.contentView)
    let toolbar = try #require(window.toolbar)
    #expect(toolbar.items.contains { $0.itemIdentifier == .toggleSidebar })
    let actions = try #require(toolbar.items.first { $0.itemIdentifier == .moreProfileActions } as? NSMenuToolbarItem)
    let delete = try #require(actions.menu.items.first { $0.action == #selector(ConfigurationWindow.deleteProfile) })
    #expect(!delete.isEnabled)
    for model in ControllerModel.allCases {
        try store.saveControllerModel(model)
        window.appearance = NSAppearance(named: .aqua)
        window.setContentSize(NSSize(width: 1110, height: 712))
        editor.reload()
        let frame = try #require(content.superview)
        frame.layoutSubtreeIfNeeded()
        content.layoutSubtreeIfNeeded()
        let diagram = try #require(descendants(content).compactMap { $0 as? ControllerDiagram }.first)
        #expect(diagram.bounds.height > 220)
        #expect(diagram.bounds.width > 220)
        let table = try #require(descendants(content).compactMap { $0 as? NSTableView }.first)
        let selectable = (0..<table.numberOfRows).filter {
            table.delegate?.tableView?(table, shouldSelectRow: $0) == true
        }
        #expect(selectable.count == model.controls.count)
        #expect((table.enclosingScrollView?.frame.height ?? 0) > 440)
        #expect(selectable.contains(table.selectedRow))
        try capture(frame, name: model.rawValue)

        window.appearance = NSAppearance(named: .darkAqua)
        window.setContentSize(window.contentMinSize)
        frame.layoutSubtreeIfNeeded()
        // Route a local click on the right edge of the knob through the entire editor.
        let layout = ControllerLayout(model: model)
        let knob = try #require(layout.parts.first { $0.control == .knobClick })
        let scale = min(
            diagram.bounds.width / ControllerLayout.size.width, diagram.bounds.height / ControllerLayout.size.height)
        let point = NSPoint(
            x: diagram.bounds.midX + (knob.center.x + 34 - ControllerLayout.size.width / 2) * scale,
            y: diagram.bounds.midY + (knob.center.y - ControllerLayout.size.height / 2) * scale)
        let click = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: diagram.convert(point, to: nil),
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1))
        diagram.mouseDown(with: click)
        frame.layoutSubtreeIfNeeded()
        let cell = try #require(
            table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true) as? NSTableCellView)
        #expect(cell.textField?.stringValue == Control.knobCW.shortTitle)
        #expect(
            descendants(content).compactMap { $0 as? NSTextField }.contains { $0.stringValue == Control.knobCW.title })
        #expect(!editor.saveButton.isEnabled)
        try capture(frame, name: model.rawValue + "-dark")
    }
}

@MainActor private func capture(_ view: NSView, name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["TUXBOX_PREVIEWS"] else { return }
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
        view.cacheDisplay(in: view.bounds, to: bitmap)
    }
    try bitmap.representation(using: .png, properties: [:])?.write(
        to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
}

@MainActor
@Test func everyControlHasAHitRegion() {
    for model in ControllerModel.allCases {
        let layout = ControllerLayout(model: model)
        var reachable = Set<Control>()
        for part in layout.parts {
            #expect(layout.hit(part.center) == part.control)
            let bounds = part.path.bounds
            for dx in [-0.35, 0, 0.35] {
                for dy in [-0.35, 0, 0.35] {
                    if let control = layout.hit(
                        NSPoint(x: bounds.midX + dx * bounds.width, y: bounds.midY + dy * bounds.height))
                    {
                        reachable.insert(control)
                    }
                }
            }
        }
        #expect(reachable == Set(model.controls))
        #expect(layout.hit(.zero) == nil)
    }
}

@MainActor private func descendants(_ view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants($0) }
}

@MainActor
@Test func editModifierComboAndSave() throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    let driver = try DriverCoordinator(store: store)
    let editor = ConfigurationWindow(driver: driver, store: store)
    let content = try #require(editor.window?.contentView)
    content.layoutSubtreeIfNeeded()
    let toggle = try #require(
        descendants(content).compactMap { $0 as? NSSwitch }.first { $0.identifier?.rawValue == "modifier" })
    toggle.state = .on
    _ = toggle.sendAction(toggle.action, to: toggle.target)
    content.layoutSubtreeIfNeeded()
    let combos = try #require(
        descendants(content).compactMap { $0 as? NSPopUpButton }.first {
            $0.itemTitles.first == L("Select second control…")
        })
    let knob = try #require(combos.itemTitles.firstIndex(where: { $0.contains(Control.knobCW.title) }))
    combos.selectItem(at: knob)
    _ = combos.sendAction(combos.action, to: combos.target)
    content.layoutSubtreeIfNeeded()
    let disclosure = try #require(
        descendants(content).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "rawToggle" })
    disclosure.performClick(nil)
    let raw = try #require(
        descendants(content).compactMap { $0 as? NSTextField }.first {
            $0.placeholderString == "KEY_LEFTMETA+KEY_Z"
        })
    raw.stringValue = "KEY_LEFTMETA+KEY_C"
    NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: raw)
    let frame = try #require(content.superview)
    frame.layoutSubtreeIfNeeded()
    try capture(frame, name: "combination")
    let save = editor.saveButton
    #expect(save.isEnabled)
    let window = try #require(editor.window)
    window.setContentSize(window.contentMinSize)
    frame.layoutSubtreeIfNeeded()
    let scroll = try #require(raw.enclosingScrollView)
    let document = try #require(scroll.documentView)
    #expect(document.frame.height > scroll.contentSize.height)
    let note = try #require(
        descendants(document).compactMap { $0 as? NSTextField }.first {
            $0.placeholderString == L("Add a note…")
        })
    note.scrollToVisible(note.bounds)
    frame.layoutSubtreeIfNeeded()
    #expect(note.visibleRect.contains(note.bounds))

    let commandS = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero,
            modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 1))
    #expect(window.performKeyEquivalent(with: commandS))
    let saved = try store.load().defaultProfile
    #expect(saved.modifierButtons == [.side])
    #expect(saved.modifierBaseActions[.side] == "KEY_LEFTMETA")
    #expect(saved.modifierMappings["side.knob_cw"] == "KEY_LEFTMETA+KEY_C")
    #expect(saved.onReleaseControls == [.side])
    #expect(!save.isEnabled)
}

@MainActor
@Test func settingsValidateBeforeApplying() throws {
    _ = NSApplication.shared
    var savedDevice: DeviceSettings?
    let device = deviceSettings(DeviceSettings()) { savedDevice = $0 }
    let form = try #require(device.panel.contentView)
    form.layoutSubtreeIfNeeded()
    try capture(try #require(form.superview), name: "device")
    let port = try #require(
        descendants(form).compactMap { $0 as? NSTextField }.first { $0.placeholderString == L("Automatic") })
    port.stringValue = "invalid"
    device.accept()
    #expect(savedDevice == nil)
    form.layoutSubtreeIfNeeded()
    try capture(try #require(form.superview), name: "device-error")
    port.stringValue = "/dev/cu.test"
    device.accept()
    #expect(savedDevice?.usbPort == "/dev/cu.test")

    var savedProfile: Profile?
    let sheet = ProfileDialog().sheet(Profile(name: ""), existing: [Profile(name: "App")], create: true) {
        savedProfile = $0
    }
    let profileForm = try #require(sheet.panel.contentView)
    profileForm.layoutSubtreeIfNeeded()
    try capture(try #require(profileForm.superview), name: "profile")
    let name = try #require(sheet.panel.initialFirstResponder as? NSTextField)
    name.stringValue = "app"
    sheet.accept()
    #expect(savedProfile == nil)
    name.stringValue = "Video"
    sheet.accept()
    #expect(savedProfile?.name == "Video")
}
