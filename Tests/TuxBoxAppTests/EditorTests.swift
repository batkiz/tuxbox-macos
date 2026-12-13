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
    let content = try #require(editor.window?.contentView)
    for model in ControllerModel.allCases {
        try store.saveControllerModel(model)
        editor.reload()
        content.layoutSubtreeIfNeeded()
        let diagram = try #require(descendants(content).compactMap { $0 as? ControllerDiagram }.first)
        #expect(diagram.image?.isValid == true)
        #expect(diagram.bounds.width > 220)
        let table = try #require(descendants(content).compactMap { $0 as? NSTableView }.first)
        #expect(table.numberOfRows == model.controls.count)
        #expect((table.enclosingScrollView?.frame.height ?? 0) > 440)
        if let folder = ProcessInfo.processInfo.environment["TUXBOX_PREVIEWS"] {
            let bitmap = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(
                to: URL(fileURLWithPath: folder).appendingPathComponent(model.rawValue + ".png"))
        }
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
    func findButton(_ title: String) throws -> NSButton {
        try #require(descendants(content).compactMap { $0 as? NSButton }.first { $0.title == L(title) })
    }
    let toggle = try findButton("Use as modifier")
    toggle.performClick(nil)
    content.layoutSubtreeIfNeeded()
    let combos = try #require(
        descendants(content).compactMap { $0 as? NSPopUpButton }.first {
            $0.itemTitles.first == L("Select second control…")
        })
    let knob = try #require(combos.itemTitles.firstIndex(where: { $0.contains(Control.knobCW.title) }))
    combos.selectItem(at: knob)
    _ = combos.sendAction(combos.action, to: combos.target)
    content.layoutSubtreeIfNeeded()
    let raw = try #require(
        descendants(content).compactMap { $0 as? NSTextField }.first {
            $0.placeholderString == "KEY_LEFTMETA+KEY_Z"
        })
    raw.stringValue = "KEY_LEFTMETA+KEY_C"
    NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: raw)
    let save = try findButton("Save")
    #expect(save.isEnabled)
    save.performClick(nil)
    let saved = try store.load().defaultProfile
    #expect(saved.modifierButtons == [.side])
    #expect(saved.modifierBaseActions[.side] == "KEY_LEFTMETA")
    #expect(saved.modifierMappings["side.knob_cw"] == "KEY_LEFTMETA+KEY_C")
    #expect(saved.onReleaseControls == [.side])
    #expect(!save.isEnabled)
}
