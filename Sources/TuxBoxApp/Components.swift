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

func alert(_ title: String, message: String = "", actions: [String]) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = L(title)
    alert.informativeText = message
    for action in actions {
        let button = alert.addButton(withTitle: L(action))
        if action == "Cancel" { button.keyEquivalent = "\u{1b}" }
    }
    return alert
}

extension Profile {
    var displayTitle: String { name == "default" ? L("Default") : name }
}

extension Control {
    var title: String { L(displayName) }

    var dial: String? {
        guard isRotary else { return nil }
        return String(rawValue.prefix { $0 != "_" })
    }
}

private let keyLabels = [
    "KEY_LEFTMETA": "⌘", "KEY_LEFTSHIFT": "⇧", "KEY_LEFTALT": "⌥", "KEY_LEFTCTRL": "⌃",
    "KEY_RIGHTMETA": "R⌘", "KEY_RIGHTSHIFT": "R⇧", "KEY_RIGHTALT": "R⌥", "KEY_RIGHTCTRL": "R⌃",
    "KEY_UP": "↑", "KEY_DOWN": "↓", "KEY_LEFT": "←", "KEY_RIGHT": "→", "KEY_ENTER": "↩",
    "KEY_TAB": "⇥", "KEY_BACKSPACE": "⌫", "KEY_MINUS": "−", "KEY_EQUAL": "=", "KEY_SPACE": L("Space"),
    "KEY_ESC": "⎋", "KEY_CAPSLOCK": "⇪", "KEY_HOME": "↖", "KEY_END": "↘", "KEY_DELETE": "⌦",
    "KEY_PAGEUP": "⇞", "KEY_PAGEDOWN": "⇟", "KEY_LEFTBRACE": "[", "KEY_RIGHTBRACE": "]",
    "KEY_APOSTROPHE": "'", "KEY_SEMICOLON": ";", "KEY_BACKSLASH": "\\", "KEY_COMMA": ",",
    "KEY_SLASH": "/", "KEY_DOT": ".", "KEY_GRAVE": "`", "KEY_NUMLOCK": "Num Lock",
    "KEY_VOLUMEUP": L("Volume Up"), "KEY_VOLUMEDOWN": L("Volume Down"), "KEY_MUTE": L("Mute"),
    "KEY_BRIGHTNESSUP": L("Brightness Up"), "KEY_BRIGHTNESSDOWN": L("Brightness Down"),
    "KEY_PLAYPAUSE": L("Play/Pause"), "KEY_NEXTSONG": L("Next Track"), "KEY_PREVIOUSSONG": L("Previous Track"),
    "KEY_ZOOMRESET": "⌘ 0", "KEY_ZOOMIN": "⌘ =", "KEY_ZOOMOUT": "⌘ −", "KEY_STOPCD": "⌘ .",
    "KEY_CONTEXT_MENU": L("Context menu"), "KEY_INSERT": "Insert",
    "BTN_LEFT": L("Left Click"), "BTN_RIGHT": L("Right Click"), "BTN_MIDDLE": L("Middle Click"),
    "REL_WHEEL:1": L("Scroll Up"), "REL_WHEEL:-1": L("Scroll Down"),
    "REL_HWHEEL:1": L("Scroll Right"), "REL_HWHEEL:-1": L("Scroll Left"), "none": "—"
]

func actionLabel(_ text: String) -> String {
    text.components(separatedBy: "+").map { key in
        if let label = keyLabels[key] { return label }
        if key.hasPrefix("KEY_KP") {
            let suffix = String(key.dropFirst(6))
            let symbol = ["PLUS": "+", "ASTERISK": "∗"][suffix] ?? keyLabels["KEY_" + suffix] ?? suffix
            return L("Keypad") + " " + symbol
        }
        return key.hasPrefix("KEY_") ? String(key.dropFirst(4)) : key
    }.joined(separator: " ")
}

/// Draw with semantic colors on each appearance change, including increased contrast.
final class Surface: NSView {
    let color: NSColor
    private let radius: CGFloat
    private let outline: NSColor?

    init(_ color: NSColor, radius: CGFloat = 0, outline: NSColor? = nil) {
        self.color = color
        self.radius = radius
        self.outline = outline
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        color.setFill()
        path.fill()
        if let outline {
            path.addClip()
            outline.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
    }
}

extension NSView {
    func embed(_ child: NSView, x: CGFloat = 0, y: CGFloat = 0) {
        addSubview(child)
        child.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: leadingAnchor, constant: x),
            child.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -x),
            child.topAnchor.constraint(equalTo: topAnchor, constant: y),
            child.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -y)
        ])
    }
}

func icon(_ name: String, size: CGFloat = 14, tint: NSColor = .controlAccentColor) -> NSImageView {
    let view = NSImageView()
    view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    view.symbolConfiguration = .init(pointSize: size, weight: .medium)
    view.contentTintColor = tint
    view.setAccessibilityElement(false)
    return view
}

func iconButton(_ symbol: String, title: String, target: AnyObject, action: Selector) -> NSButton {
    let button = NSButton(
        image: NSImage(systemSymbolName: symbol, accessibilityDescription: L(title))!,
        target: target, action: action)
    button.bezelStyle = .accessoryBarAction
    button.isBordered = false
    button.contentTintColor = .secondaryLabelColor
    button.toolTip = L(title)
    button.setAccessibilityLabel(L(title))
    return button
}

private let groupBackground = NSColor(name: nil) { appearance in
    if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
        return .white.withAlphaComponent(0.065)
    }
    return .controlBackgroundColor
}

func group(_ items: [NSView], spacing: CGFloat = 12) -> NSView {
    let background = Surface(groupBackground, radius: 12, outline: .labelColor.withAlphaComponent(0.11))
    background.embed(column(items, spacing: spacing), x: 14, y: 13)
    return background
}

func settingRow(_ title: String, _ control: NSControl) -> NSStackView {
    let titleLabel = label(L(title))
    titleLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
    control.setAccessibilityLabel(L(title))
    return row(titleLabel, spacer(), control)
}

func section(_ title: String, _ content: NSView) -> NSStackView {
    column([label(L(title), weight: .semibold), content], spacing: 8)
}

func hint(_ text: String) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: L(text))
    field.font = .systemFont(ofSize: 12)
    field.textColor = .secondaryLabelColor
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
}

extension Control {
    var symbol: String {
        switch self {
        case .side: "rectangle.lefthalf.inset.filled"
        case .top: "rectangle.tophalf.inset.filled"
        case .tall: "rectangle.portrait"
        case .short: "square"
        case .c1: "1.circle"
        case .c2: "2.circle"
        case .tour: "circle.hexagongrid"
        case .dpadUp: "arrow.up"
        case .dpadDown: "arrow.down"
        case .dpadLeft: "arrow.left"
        case .dpadRight: "arrow.right"
        case .scrollUp: "chevron.up"
        case .scrollDown: "chevron.down"
        case .knobCW, .dialCW: "arrow.clockwise"
        case .knobCCW, .dialCCW: "arrow.counterclockwise"
        case .knobClick, .dialClick, .scrollClick: "circle.inset.filled"
        }
    }

    var shortTitle: String {
        switch self {
        case .dpadUp, .scrollUp: L("Up")
        case .dpadDown, .scrollDown: L("Down")
        case .dpadLeft: L("Left")
        case .dpadRight: L("Right")
        case .knobCW, .dialCW: L("Clockwise")
        case .knobCCW, .dialCCW: L("Counterclockwise")
        case .knobClick, .dialClick, .scrollClick: L("Click")
        default: title
        }
    }
}
