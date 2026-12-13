import AppKit
import TuxBoxCore

/// Upstream drawings have a hidden group per control and a second layer
/// prefixed with m_ for modifiers. Only decode a drawing when the selection changes.
final class ControllerDiagram: NSImageView {
    private var source: XMLDocument?
    private var groups: [String: (XMLElement, XMLElement)] = [:]
    private var currentModel: ControllerModel?
    private var selection: [String] = []

    func show(model: ControllerModel, control: Control, modifier: Control?) {
        let ids = [modifier.map { "m_" + $0.rawValue }, modifier == control ? nil : control.rawValue].compactMap { $0 }
        guard currentModel != model || selection != ids else { return }
        if currentModel != model {
            guard let url = appLocalizationBundle.url(forResource: "tourbox_" + model.rawValue, withExtension: "svg"),
                let svg = try? XMLDocument(contentsOf: url, options: [.nodeLoadExternalEntitiesNever]),
                let hidden = try? svg.nodes(forXPath: "//*[@style='display:none']")
            else { return }
            // NSImage's SVG decoder can ignore display:none on a group.
            // Remove the hidden layers before handing the drawing to AppKit.
            groups.removeAll()
            for case let element as XMLElement in hidden {
                guard let id = element.attribute(forName: "id")?.stringValue,
                    let parent = element.parent as? XMLElement
                else { continue }
                groups[id] = (parent, element)
                element.detach()
                element.removeAttribute(forName: "style")
            }
            source = svg
            currentModel = model
        }
        for id in selection { groups[id]?.1.detach() }
        selection = ids
        for id in ids {
            if let (parent, layer) = groups[id] { parent.addChild(layer) }
        }
        guard let source else { return }
        image = NSImage(data: source.xmlData)
        imageScaling = .scaleProportionallyUpOrDown
        setAccessibilityLabel(control.title)
    }
}
