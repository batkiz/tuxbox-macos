import AppKit
import TuxBoxCore

/// Keycaps use the same labels as the sidebar. Long chords fall back to a
/// single, truncatable line instead of widening the inspector.
final class ShortcutPreview: NSView {
    private let caps = NSStackView()
    private let message = label("", size: 14, weight: .medium)
    private var hasKeycaps = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        caps.orientation = .horizontal
        caps.alignment = .centerY
        caps.spacing = 5
        for view in [caps, message] {
            addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.centerXAnchor.constraint(equalTo: centerXAnchor).isActive = true
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        message.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor).isActive = true
        heightAnchor.constraint(equalToConstant: 55).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ value: String, recording: Bool) {
        let valid = !ActionParser.parse(value).isEmpty
        hasKeycaps = !recording && valid
        caps.arrangedSubviews.forEach { $0.removeFromSuperview() }
        message.textColor = .secondaryLabelColor
        if recording {
            message.stringValue = L("Press a shortcut…")
            message.textColor = .controlAccentColor
        } else if value == "none" {
            message.stringValue = L("Not assigned")
        } else if !valid {
            message.stringValue = L("Unknown key")
            message.textColor = .systemRed
        } else {
            message.stringValue = actionLabel(value)
            for key in value.components(separatedBy: "+").prefix(8) {
                let name = actionLabel(key)
                let cap = Surface(.windowBackgroundColor, radius: 8, outline: .separatorColor)
                let text = label(name, size: name.count <= 2 ? 21 : 14, weight: .medium)
                text.alignment = .center
                text.setContentCompressionResistancePriority(.required, for: .horizontal)
                cap.embed(text, x: 9)
                cap.widthAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
                cap.heightAnchor.constraint(equalToConstant: 36).isActive = true
                caps.addArrangedSubview(cap)
            }
            if value.split(separator: "+").count > 8 { hasKeycaps = false }
        }
        toolTip = value
        setAccessibilityLabel(message.stringValue)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        caps.isHidden = !hasKeycaps || caps.fittingSize.width > bounds.width
        message.isHidden = !caps.isHidden
    }
}
