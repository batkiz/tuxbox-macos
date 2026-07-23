import Foundation

public enum TransportState: Equatable, Sendable {
    case stopped
    case searching
    case connecting(String)
    case connected(String)
    case failed(String)

    public var description: String {
        switch self {
        case .stopped: "Stopped"
        case .searching: "Searching"
        case .connecting(let name): "Connecting to \(name)"
        case .connected(let name): "Connected to \(name)"
        case .failed(let message): "Error: \(message)"
        }
    }
}

public protocol TourBoxTransportDelegate: AnyObject {
    func transport(_ transport: AnyObject, didReceive byte: UInt8)
    func transport(_ transport: AnyObject, didChange state: TransportState)
}

public protocol TourBoxTransport: AnyObject {
    var delegate: TourBoxTransportDelegate? { get set }
    var state: TransportState { get }
    func start()
    func stop()
    func sendHaptics(_ config: HapticConfig)
}
