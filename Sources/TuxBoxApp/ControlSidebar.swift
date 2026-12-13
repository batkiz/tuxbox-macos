import AppKit
import TuxBoxCore

/// One row per control, with nonselectable section headings for each physical group.
final class ControlSidebar: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private enum Entry {
        case heading(String)
        case control(Control)
    }

    var onSelect: ((Control) -> Void)?
    private let table = NSTableView()
    private var entries = [Entry]()
    private var profile = Profile(name: "default")
    private var selecting = false

    override func loadView() {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        table.delegate = self
        table.dataSource = self
        table.headerView = nil
        table.style = .inset
        table.backgroundColor = .clear
        table.focusRingType = .none
        table.floatsGroupRows = false
        table.allowsEmptySelection = false
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        let content = NSTableColumn(identifier: .init("binding"))
        content.resizingMask = .autoresizingMask
        table.addTableColumn(content)
        table.setAccessibilityLabel(L("Controls"))
        scroll.documentView = table
        view = scroll
    }

    func load(_ profile: Profile, model: ControllerModel) {
        self.profile = profile
        selecting = true
        entries.removeAll()
        let sections: [(String, [Control])] = [
            ("Buttons", [.side, .top, .tall, .short, .c1, .c2, .tour]),
            ("D-pad", [.dpadUp, .dpadDown, .dpadLeft, .dpadRight]),
            ("Scroll wheel", [.scrollUp, .scrollDown, .scrollClick]),
            ("Knob", [.knobCW, .knobCCW, .knobClick]),
            ("Dial", [.dialCW, .dialCCW, .dialClick])
        ]
        for (title, controls) in sections {
            let visible = controls.filter { model.controls.contains($0) }
            guard !visible.isEmpty else { continue }
            entries.append(.heading(L(title)))
            entries += visible.map(Entry.control)
        }
        table.reloadData()
        selecting = false
    }

    func update(_ profile: Profile) {
        guard self.profile != profile else { return }
        self.profile = profile
        table.reloadData(forRowIndexes: IndexSet(entries.indices), columnIndexes: IndexSet(integer: 0))
    }

    func select(_ control: Control) {
        guard
            let index = entries.firstIndex(where: {
                if case .control(let candidate) = $0 { return candidate == control }
                return false
            })
        else { return }
        selecting = true
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
        selecting = false
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    private func isHeading(_ row: Int) -> Bool {
        if case .heading = entries[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        !isHeading(row)
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        isHeading(row) ? 31 : 25
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        isHeading(row) ? nil : ControlRow()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch entries[row] {
        case .heading(let name):
            let field = label(name, size: 12, weight: .semibold, color: .secondaryLabelColor)
            let cell = NSTableCellView()
            cell.embed(field, x: 4, y: 7)
            cell.setAccessibilityLabel(name)
            return cell
        case .control(let control):
            let modifier = profile.modifierButtons.contains(control)
            let action = modifier ? profile.modifierBaseActions[control] : profile.mappings[control]
            let summary = actionLabel(action ?? "none")
            let cell = NSTableCellView()
            let glyph = icon(control.symbol, size: 13)
            glyph.widthAnchor.constraint(equalToConstant: 18).isActive = true
            let title = label(control.shortTitle)
            title.setContentCompressionResistancePriority(.init(490), for: .horizontal)
            let detail = label(summary, size: 12, weight: .medium, color: .secondaryLabelColor)
            detail.alignment = .right
            let stack = NSStackView(views: [glyph, title])
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = 7
            if modifier { stack.addArrangedSubview(icon("command", size: 10, tint: .secondaryLabelColor)) }
            if profile.doublePressActions[control] != nil { stack.addArrangedSubview(caption("×2")) }
            stack.addArrangedSubview(spacer())
            stack.addArrangedSubview(detail)
            cell.embed(stack, x: 3)
            cell.textField = title
            cell.imageView = glyph
            cell.setAccessibilityLabel(control.title + ", " + summary)
            cell.toolTip = [control.title, action, profile.comments[control]].compactMap { $0 }.joined(separator: "\n")
            return cell
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !selecting, entries.indices.contains(table.selectedRow),
            case .control(let control) = entries[table.selectedRow]
        else { return }
        onSelect?(control)
    }
}

/// Retain a visible selection while the inspector has keyboard focus.
private final class ControlRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        if isEmphasized {
            super.drawSelection(in: dirtyRect)
        } else {
            NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 8, dy: 0), xRadius: 7, yRadius: 7).fill()
        }
    }
}
