import AppKit
import TuxBoxCore

func label(
    _ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular,
    color: NSColor = .labelColor
) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.textColor = color
    field.font = .systemFont(ofSize: size, weight: weight)
    field.lineBreakMode = .byTruncatingTail
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
}

func caption(_ text: String) -> NSTextField {
    label(text, size: 12, weight: .medium, color: .secondaryLabelColor)
}

func row(_ items: NSView..., spacing: CGFloat = 8) -> NSStackView {
    let stack = NSStackView(views: items)
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = spacing
    return stack
}

func column(_ items: [NSView], spacing: CGFloat = 10) -> NSStackView {
    let stack = NSStackView(views: items)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = spacing
    for item in items { item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    return stack
}

func divider() -> NSBox {
    let box = NSBox()
    box.boxType = .separator
    return box
}

func spacer() -> NSView {
    let view = NSView()
    view.setContentHuggingPriority(.init(1), for: .horizontal)
    return view
}

func button(_ title: String, symbol: String? = nil, target: AnyObject, action: Selector) -> NSButton {
    let button = NSButton(title: L(title), target: target, action: action)
    button.bezelStyle = .rounded
    if let symbol {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: L(title))
        button.imagePosition = .imageLeading
    }
    return button
}

func popup(_ titles: [String], selected: Int = 0) -> NSPopUpButton {
    let popup = NSPopUpButton()
    popup.addItems(withTitles: titles.map(L))
    popup.selectItem(at: selected)
    return popup
}

func form(_ rows: [(String, NSView)]) -> NSGridView {
    let grid = NSGridView(views: rows.map { [label(L($0.0)), $0.1] })
    grid.column(at: 0).xPlacement = .trailing
    grid.column(at: 1).xPlacement = .fill
    grid.column(at: 1).width = 255
    grid.rowAlignment = .firstBaseline
    grid.rowSpacing = 10
    grid.columnSpacing = 12
    grid.frame.size = grid.fittingSize
    return grid
}

func alert(_ title: String, message: String = "", actions: [String], accessory: NSView? = nil) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = L(title)
    alert.informativeText = message
    for action in actions {
        let button = alert.addButton(withTitle: L(action))
        if action == "Cancel" { button.keyEquivalent = "\u{1b}" }
    }
    alert.accessoryView = accessory
    return alert
}

extension Control {
    var title: String { L(displayName) }

    var dial: String? {
        guard isRotary else { return nil }
        return String(rawValue.prefix { $0 != "_" })
    }
}

func actionLabel(_ text: String) -> String {
    let keys = [
        "KEY_LEFTMETA": "⌘", "KEY_LEFTSHIFT": "⇧", "KEY_LEFTALT": "⌥", "KEY_LEFTCTRL": "⌃",
        "KEY_RIGHTMETA": "R⌘", "KEY_RIGHTSHIFT": "R⇧", "KEY_RIGHTALT": "R⌥", "KEY_RIGHTCTRL": "R⌃",
        "KEY_UP": "↑", "KEY_DOWN": "↓", "KEY_LEFT": "←", "KEY_RIGHT": "→", "KEY_ENTER": "↩",
        "KEY_TAB": "⇥", "KEY_BACKSPACE": "⌫", "KEY_MINUS": "−", "KEY_EQUAL": "=", "KEY_SPACE": "Space",
        "KEY_ZOOMRESET": "⌘ 0", "KEY_ZOOMIN": "⌘ =", "KEY_ZOOMOUT": "⌘ −", "KEY_STOPCD": "⌘ .",
        "KEY_CONTEXT_MENU": L("Context menu"), "KEY_INSERT": "Insert",
        "BTN_LEFT": L("Left Click"), "BTN_RIGHT": L("Right Click"), "BTN_MIDDLE": L("Middle Click"),
        "REL_WHEEL:1": L("Scroll Up"), "REL_WHEEL:-1": L("Scroll Down"),
        "REL_HWHEEL:1": L("Scroll Right"), "REL_HWHEEL:-1": L("Scroll Left"), "none": "—"
    ]
    return text.components(separatedBy: "+").map { keys[$0] ?? $0.replacingOccurrences(of: "KEY_", with: "") }
        .joined(separator: " ")
}
