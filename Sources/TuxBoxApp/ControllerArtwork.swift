import AppKit
import TuxBoxCore

// All geometry is in ControllerLayout's flipped coordinate system. The
// graphite finish stays constant when the window's appearance changes.
private func gray(_ level: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: level * 0.965, green: level * 0.985, blue: level * 1.04, alpha: alpha)
}

private extension NSBezierPath {
    func stroke(_ color: NSColor, width: CGFloat) {
        color.setStroke()
        lineWidth = width
        stroke()
    }

    func shade(_ start: NSColor, _ end: NSColor, angle: CGFloat = 76) {
        NSGradient(starting: start, ending: end)?.draw(in: self, angle: angle)
    }

    func shadow(_ distance: CGFloat, blur: CGFloat, opacity: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(opacity)
        shadow.shadowOffset = NSSize(width: 0, height: -distance)
        shadow.shadowBlurRadius = blur
        shadow.set()
        gray(0.08).setFill()
        fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    func inset(_ amount: CGFloat) -> NSBezierPath {
        let path = copy() as! NSBezierPath
        var transform = AffineTransform()
        transform.translate(x: bounds.midX, y: bounds.midY)
        transform.scale(x: 1 - 2 * amount / bounds.width, y: 1 - 2 * amount / bounds.height)
        transform.translate(x: -bounds.midX, y: -bounds.midY)
        path.transform(using: transform)
        return path
    }
}

extension ControllerLayout {
    func draw(selected: Control, modifier: Control?, hover: Control?) {
        body.shadow(11, blur: 20, opacity: 0.2)
        body.shadow(5, blur: 6, opacity: 0.3)
        body.stroke(gray(0.075), width: 3)
        body.shade(gray(0.45), gray(0.07))
        let face = body.inset(4)
        face.shade(gray(0.31), gray(0.155), angle: 64)
        face.stroke(gray(0.06, 0.7), width: 1)
        face.inset(1).stroke(gray(0.82, 0.12), width: 1.4)
        for part in parts {
            part.draw(selected: selected, modifier: modifier, hover: hover)
        }
    }
}

private extension ControllerLayout.Part {
    func contains(_ key: Control) -> Bool {
        if key == control { return true }
        guard let dial = key.dial else { return false }
        return control.rawValue == dial + "_click"
    }

    func draw(selected: Control, modifier: Control?, hover: Control?) {
        let wheel = control == .knobClick || control == .dialClick
        path.inset(-3).shade(gray(0.04), gray(0.37))
        path.shadow(3, blur: 4, opacity: 0.85)
        path.stroke(gray(0.04), width: 3.5)
        path.shade(gray(0.46), gray(0.095))
        let face = path.inset(2)
        face.shade(gray(0.295), gray(0.145))
        if wheel { drawWheel(face) }
        if let modifier, modifier != selected, contains(modifier) {
            highlight(modifier, tint: .systemOrange)
        }
        if contains(selected) { highlight(selected, tint: .controlAccentColor) }
        if let hover, contains(hover) { highlight(hover, tint: .white, hovering: true) }
        drawDetails(selected: contains(selected) || modifier == control)
    }

    /// Clip to the same segments used for hit testing. The center can be
    /// held as a modifier while one of the two directions is selected.
    func highlight(_ key: Control, tint: NSColor, hovering: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var target = path
        switch key {
        case .knobClick, .dialClick:
            target = NSBezierPath(ovalIn: hub)
        case .knobCW, .knobCCW, .dialCW, .dialCCW:
            var half = path.bounds.insetBy(dx: -6, dy: -6)
            half.size.width /= 2
            if key == .knobCW || key == .dialCW { half.origin.x += half.width }
            half.clip()
            let rim = NSBezierPath(rect: half)
            rim.appendOval(in: hub)
            rim.windingRule = .evenOdd
            rim.addClip()
        case .scrollUp, .scrollDown, .scrollClick:
            var third = path.bounds.insetBy(dx: -6, dy: 0)
            third.size.height = scrollStep
            switch key {
            case .scrollUp: third.origin.y -= 6; third.size.height += 6
            case .scrollDown: third.origin.y += 2 * scrollStep; third.size.height += 6
            default: third.origin.y += scrollStep
            }
            third.clip()
        default: break
        }
        if hovering {
            tint.withAlphaComponent(0.17).setFill()
            target.fill()
            target.stroke(tint.withAlphaComponent(0.8), width: 2)
        } else {
            target.stroke(tint.withAlphaComponent(0.32), width: 11)
            target.inset(2).shade(tint.withAlphaComponent(0.76), tint.withAlphaComponent(0.36))
            target.stroke(tint.blended(withFraction: 0.26, of: .white) ?? tint, width: 3)
        }
    }

    func drawWheel(_ face: NSBezierPath) {
        let count = control == .dialClick ? 16 : 10
        let radius = face.bounds.width / 2
        for index in 0..<count {
            NSGraphicsContext.saveGraphicsState()
            var transform = AffineTransform()
            transform.translate(x: center.x, y: center.y)
            transform.rotate(byDegrees: CGFloat(index) * 360 / CGFloat(count))
            (transform as NSAffineTransform).concat()
            let groove = NSBezierPath(
                roundedRect: NSRect(x: -3, y: radius * 0.54, width: 6, height: radius * 0.38), xRadius: 3, yRadius: 3)
            groove.stroke(gray(0.48, 0.45), width: 1.5)
            groove.shade(gray(0.06), gray(0.24), angle: 0)
            NSGraphicsContext.restoreGraphicsState()
        }
        let hub = face.inset(radius * 0.54)
        hub.shade(gray(0.17), gray(0.27))
        hub.stroke(gray(0.11), width: 1)
        hub.inset(2).shade(gray(0.31), gray(0.18))
    }

    func drawDetails(selected: Bool) {
        let ink = selected ? NSColor.white : gray(0.82)
        switch control {
        case .tall, .scrollClick:
            let count = control == .tall ? 3 : 9
            for i in 0..<count {
                let y = center.y + CGFloat(i - count / 2) * (control == .tall ? 14 : 8)
                let bar = NSBezierPath(
                    roundedRect: NSRect(x: center.x - 11, y: y - 2, width: 22, height: 4), xRadius: 2, yRadius: 2)
                bar.shade(gray(0.055), gray(0.34), angle: 90)
            }
        case .c1, .c2:
            let text = control.title as NSString
            let style: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: ink
            ]
            let size = text.size(withAttributes: style)
            text.draw(at: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: style)
        case .dpadUp, .dpadDown, .dpadLeft, .dpadRight:
            let arrows: [Control: String] = [.dpadUp: "▲", .dpadLeft: "◀", .dpadRight: "▶", .dpadDown: "▼"]
            let mark = (arrows[control] ?? "") as NSString
            let style: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10), .foregroundColor: ink.withAlphaComponent(0.64)
            ]
            let size = mark.size(withAttributes: style)
            mark.draw(at: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: style)
        case .top:
            let ridge = NSBezierPath(
                roundedRect: NSRect(x: center.x - 33, y: center.y - 2, width: 66, height: 4), xRadius: 2, yRadius: 2)
            ridge.shade(gray(0.1), gray(0.39), angle: 90)
        default: break
        }
    }
}
