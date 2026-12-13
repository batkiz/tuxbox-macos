import AppKit

/// A document-modal form. The parent retains the sheet until Save or Cancel.
final class SettingsSheet: NSObject {
    struct InvalidValue: Error {
        let message: String
        let field: NSTextField
    }

    let panel = NSPanel(
        contentRect: .zero, styleMask: [.titled, .fullSizeContentView],
        backing: .buffered, defer: false)
    private let message: NSTextField
    private let save: () throws -> Void

    init(title: String, symbol: String, info: String, sections: [NSView], save: @escaping () throws -> Void) {
        self.save = save
        message = hint(info)
        super.init()
        panel.title = L(title)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.hidesOnDeactivate = false
        let width: CGFloat = 430
        message.preferredMaxLayoutWidth = width
        let heading = row(icon(symbol, size: 19), label(panel.title, size: 18, weight: .semibold))
        let header = column([heading, message], spacing: 8)
        let cancel = button("Cancel", target: self, action: #selector(dismiss))
        let apply = button("Save", target: self, action: #selector(accept))
        cancel.keyEquivalent = "\u{1b}"
        apply.keyEquivalent = "\r"
        for button in [cancel, apply] {
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 86).isActive = true
        }
        let stack = column([header] + sections + [row(spacer(), cancel, apply)], spacing: 18)
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        panel.contentView?.embed(stack, x: 24, y: 22)
        panel.setContentSize(NSSize(width: width + 48, height: stack.fittingSize.height + 44))
    }

    func present(in parent: NSWindow) {
        parent.beginSheet(panel) { [self] _ in panel.orderOut(nil) }
    }

    @objc private func dismiss() { panel.sheetParent?.endSheet(panel, returnCode: .cancel) }

    @objc func accept() {
        do {
            try save()
            panel.sheetParent?.endSheet(panel, returnCode: .OK)
        } catch let invalid as InvalidValue {
            message.textColor = .systemRed
            message.stringValue = L(invalid.message)
            invalid.field.selectText(nil)
        } catch {
            NSApp.presentError(error, modalFor: panel, delegate: nil, didPresent: nil, contextInfo: nil)
        }
    }
}

/// Preserve a common editing width across free-text fields in a group.
func settingsGroup(_ rows: [(String, NSControl)]) -> NSView {
    var items = [NSView]()
    for (title, control) in rows {
        if !items.isEmpty { items.append(divider()) }
        if let field = control as? NSTextField {
            field.widthAnchor.constraint(equalToConstant: 218).isActive = true
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            field.bezelStyle = .roundedBezel
            field.lineBreakMode = .byTruncatingTail
            field.cell?.isScrollable = true
        }
        if let toggle = control as? NSSwitch { toggle.controlSize = .small }
        items.append(title.isEmpty ? row(spacer(), control) : settingRow(title, control))
    }
    return group(items, spacing: 7)
}
