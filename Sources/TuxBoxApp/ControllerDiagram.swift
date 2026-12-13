import AppKit
import TuxBoxCore

/// Drawing and hit testing share a top-left origin in device coordinates.
/// The middle of a wheel is its click. Its left/right (scroll: top/bottom)
/// edges select the two directions.
struct ControllerLayout {
    struct Part {
        let control: Control
        let path: NSBezierPath
        var center: NSPoint { NSPoint(x: path.bounds.midX, y: path.bounds.midY) }

        var hub: NSRect { path.bounds.insetBy(dx: path.bounds.width / 4, dy: path.bounds.height / 4) }
        var scrollStep: CGFloat { path.bounds.height / 3 }

        func hit(_ point: NSPoint) -> Control? {
            guard path.contains(point) else { return nil }
            switch control {
            case .scrollClick:
                let y = point.y - center.y
                if abs(y) < scrollStep / 2 { return .scrollClick }
                return y < 0 ? .scrollUp : .scrollDown
            case .knobClick, .dialClick:
                let dx = point.x - center.x
                let dy = point.y - center.y
                if hypot(dx, dy) < hub.width / 2 { return control }
                if control == .knobClick { return dx < 0 ? .knobCCW : .knobCW }
                return dx < 0 ? .dialCCW : .dialCW
            default: return control
            }
        }
    }

    static let size = NSSize(width: 526, height: 468)
    let model: ControllerModel
    let body = NSBezierPath()
    private(set) var parts = [Part]()

    init(model: ControllerModel) {
        self.model = model
        if model == .lite {
            body.appendRoundedRect(NSRect(x: 46, y: 22, width: 434, height: 409), xRadius: 112, yRadius: 112)
            add(.top, rect: NSRect(x: 179, y: 69, width: 126, height: 49), radius: 24)
            add(.scrollClick, rect: NSRect(x: 110, y: 115, width: 34, height: 78), radius: 13)
            add(.knobClick, center: NSPoint(x: 261, y: 223), radius: 52)
            add(.c1, center: NSPoint(x: 362, y: 155), radius: 21)
            add(.c2, center: NSPoint(x: 414, y: 191), radius: 21)
            add(.tour, center: NSPoint(x: 171, y: 310), radius: 24)
            paddles(x: 316, y: 268)
        } else {
            body.move(to: NSPoint(x: 107, y: 36))
            body.curve(
                to: NSPoint(x: 352, y: 22), controlPoint1: NSPoint(x: 225, y: 35), controlPoint2: NSPoint(x: 278, y: 18)
            )
            body.curve(
                to: NSPoint(x: 480, y: 85), controlPoint1: NSPoint(x: 446, y: 26), controlPoint2: NSPoint(x: 475, y: 46)
            )
            body.curve(
                to: NSPoint(x: 488, y: 391), controlPoint1: NSPoint(x: 491, y: 156),
                controlPoint2: NSPoint(x: 486, y: 272))
            body.curve(
                to: NSPoint(x: 394, y: 423), controlPoint1: NSPoint(x: 489, y: 434),
                controlPoint2: NSPoint(x: 443, y: 445))
            body.curve(
                to: NSPoint(x: 258, y: 426), controlPoint1: NSPoint(x: 339, y: 409),
                controlPoint2: NSPoint(x: 331, y: 441))
            body.curve(
                to: NSPoint(x: 91, y: 426), controlPoint1: NSPoint(x: 186, y: 411),
                controlPoint2: NSPoint(x: 145, y: 428))
            body.curve(
                to: NSPoint(x: 39, y: 217), controlPoint1: NSPoint(x: 26, y: 425), controlPoint2: NSPoint(x: 17, y: 355)
            )
            body.curve(
                to: NSPoint(x: 107, y: 36), controlPoint1: NSPoint(x: 58, y: 110), controlPoint2: NSPoint(x: 37, y: 56))
            body.close()
            let side = NSBezierPath(roundedRect: NSRect(x: 34, y: 112, width: 16, height: 87), xRadius: 6, yRadius: 6)
            side.rotate(6)
            parts.append(Part(control: .side, path: side))
            add(.top, rect: NSRect(x: 193, y: 78, width: 122, height: 46), radius: 20)
            add(.scrollClick, rect: NSRect(x: 119, y: 108, width: 31, height: 86), radius: 11)
            add(.c1, center: NSPoint(x: 374, y: 161), radius: 19)
            add(.c2, center: NSPoint(x: 429, y: 161), radius: 19)
            add(.knobClick, center: NSPoint(x: 275, y: 212), radius: 45)
            add(.tour, center: NSPoint(x: 222, y: 256), radius: 19)
            add(.dialClick, center: NSPoint(x: 146, y: 315), radius: 58)
            paddles(x: 352, y: 250)
            for (i, key) in [Control.dpadUp, .dpadRight, .dpadDown, .dpadLeft].enumerated() {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: 259, y: 296))
                path.curve(
                    to: NSPoint(x: 264, y: 291), controlPoint1: NSPoint(x: 259, y: 292),
                    controlPoint2: NSPoint(x: 260, y: 291))
                path.line(to: NSPoint(x: 286, y: 291))
                path.curve(
                    to: NSPoint(x: 291, y: 296), controlPoint1: NSPoint(x: 290, y: 291),
                    controlPoint2: NSPoint(x: 291, y: 292))
                path.line(to: NSPoint(x: 291, y: 316))
                path.line(to: NSPoint(x: 275, y: 331))
                path.line(to: NSPoint(x: 259, y: 316))
                path.close()
                path.rotate(CGFloat(i) * 90, around: NSPoint(x: 275, y: 338))
                parts.append(Part(control: key, path: path))
            }
        }
    }

    private mutating func paddles(x: CGFloat, y: CGFloat) {
        let tall = NSBezierPath()
        tall.move(to: NSPoint(x: x - 6, y: y + 109))
        tall.curve(
            to: NSPoint(x: x + 1, y: y + 28),
            controlPoint1: NSPoint(x: x + 3, y: y + 85), controlPoint2: NSPoint(x: x - 1, y: y + 53))
        tall.curve(
            to: NSPoint(x: x + 48, y: y + 20),
            controlPoint1: NSPoint(x: x + 1, y: y - 8), controlPoint2: NSPoint(x: x + 43, y: y - 8))
        tall.curve(
            to: NSPoint(x: x + 44, y: y + 111),
            controlPoint1: NSPoint(x: x + 52, y: y + 42), controlPoint2: NSPoint(x: x + 48, y: y + 98))
        tall.curve(
            to: NSPoint(x: x + 36, y: y + 118),
            controlPoint1: NSPoint(x: x + 43, y: y + 117), controlPoint2: NSPoint(x: x + 40, y: y + 118))
        tall.line(to: NSPoint(x: x, y: y + 118))
        tall.curve(
            to: NSPoint(x: x - 6, y: y + 109),
            controlPoint1: NSPoint(x: x - 6, y: y + 118), controlPoint2: NSPoint(x: x - 8, y: y + 115))
        parts.append(Part(control: .tall, path: tall))
        add(.short, rect: NSRect(x: x + 61, y: y + 34, width: 49, height: 84), radius: 18)
    }

    private mutating func add(_ control: Control, rect: NSRect, radius: CGFloat) {
        parts.append(Part(control: control, path: NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)))
    }

    private mutating func add(_ control: Control, center: NSPoint, radius: CGFloat) {
        let rect = NSRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        parts.append(Part(control: control, path: NSBezierPath(ovalIn: rect)))
    }

    func hit(_ point: NSPoint) -> Control? {
        for part in parts {
            if let control = part.hit(point) { return control }
        }
        return nil
    }
}

private extension NSBezierPath {
    func rotate(_ degrees: CGFloat, around point: NSPoint? = nil) {
        let center = point ?? NSPoint(x: bounds.midX, y: bounds.midY)
        var transform = AffineTransform()
        transform.translate(x: center.x, y: center.y)
        transform.rotate(byDegrees: degrees)
        transform.translate(x: -center.x, y: -center.y)
        self.transform(using: transform)
    }
}

final class ControllerDiagram: NSView {
    var onSelect: ((Control) -> Void)?
    var onHover: ((Control?) -> Void)?
    private var device = ControllerLayout(model: .elite)
    private var selection: Control = .side
    private var modifier: Control?
    private var hover: Control? {
        didSet {
            if hover != oldValue {
                onHover?(hover)
                needsDisplay = true
            }
        }
    }
    override var isFlipped: Bool { true }

    func show(model: ControllerModel, control: Control, modifier: Control?) {
        if model != device.model {
            device = ControllerLayout(model: model)
            hover = nil
        }
        selection = control
        self.modifier = modifier
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(control.title)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [
                    .activeInKeyWindow, .inVisibleRect,
                    .mouseMoved, .mouseEnteredAndExited, .cursorUpdate
                ], owner: self))
    }

    private var scale: CGFloat {
        min(1.25, bounds.width / ControllerLayout.size.width, bounds.height / ControllerLayout.size.height)
    }

    private var origin: NSPoint {
        NSPoint(
            x: bounds.midX - scale * ControllerLayout.size.width / 2,
            y: bounds.midY - scale * ControllerLayout.size.height / 2)
    }

    private func hit(_ event: NSEvent) -> Control? {
        let point = convert(event.locationInWindow, from: nil)
        guard scale > 0 else { return nil }
        return device.hit(NSPoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale))
    }

    override func mouseDown(with event: NSEvent) {
        if let control = hit(event) { onSelect?(control) }
    }

    override func mouseMoved(with event: NSEvent) {
        hover = hit(event)
        (hover == nil ? NSCursor.arrow : .pointingHand).set()
    }

    override func cursorUpdate(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { hover = nil }

    override func draw(_ dirtyRect: NSRect) {
        guard scale > 0 else { return }
        var transform = AffineTransform()
        transform.translate(x: origin.x, y: origin.y)
        transform.scale(scale)
        (transform as NSAffineTransform).concat()
        device.draw(selected: selection, modifier: modifier, hover: hover)
    }
}
