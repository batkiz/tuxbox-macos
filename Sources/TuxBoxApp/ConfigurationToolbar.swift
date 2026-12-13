import AppKit

extension NSToolbarItem.Identifier {
    static let addProfile = Self("NewProfile")
    static let moreProfileActions = Self("ProfileActions")
    static let deviceSettings = Self("DeviceSettings")
    static let saveChanges = Self("SaveMappings")
}

extension ConfigurationWindow: NSToolbarDelegate {
    func installToolbar(in window: NSWindow) {
        let toolbar = NSToolbar(identifier: "ConfigurationToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbarStyle = .unified
        window.toolbar = toolbar
        window.titlebarSeparatorStyle = .none
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .toggleSidebar, .sidebarTrackingSeparator, .addProfile, .moreProfileActions, .flexibleSpace,
            .deviceSettings, .saveChanges
        ]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        func command(_ title: String, _ symbol: String, _ selector: Selector) -> NSToolbarItem {
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = L(title)
            item.toolTip = item.label
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: item.label)
            item.target = self
            item.action = selector
            return item
        }
        switch id {
        case .addProfile: return command("New Profile", "plus", #selector(newProfile))
        case .moreProfileActions:
            let item = NSMenuToolbarItem(itemIdentifier: id)
            item.label = L("Profile actions")
            item.toolTip = item.label
            item.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: item.label)
            item.showsIndicator = false
            item.menu = profileMenu
            return item
        case .deviceSettings: return command("Device settings", "gearshape", #selector(settings))
        case .saveChanges:
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = L("Save")
            item.view = saveButton
            item.visibilityPriority = .high
            return item
        default: return nil
        }
    }

    func makeProfileMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ symbol: String, _ action: Selector) {
            let entry = menu.addItem(withTitle: L(title), action: action, keyEquivalent: "")
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            entry.target = self
        }
        add("Profile settings", "slider.horizontal.3", #selector(editProfile))
        add("Duplicate", "plus.square.on.square", #selector(duplicateProfile))
        add("Delete", "trash", #selector(deleteProfile))
        menu.addItem(.separator())
        add("Import", "square.and.arrow.down", #selector(importProfile))
        add("Export", "square.and.arrow.up", #selector(exportProfile))
        menu.addItem(.separator())
        add("Reload Profiles", "arrow.clockwise", #selector(reload))
        return menu
    }
}
