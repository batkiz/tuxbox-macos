import Foundation

public struct DriverOptions {
    public var connection: ConnectionMode?
    public var port: String?
    public var configURL: URL?
    public var background = false
    public var verbose = false

    public init() {}

    public init(arguments: [String]) throws {
        var args = arguments.makeIterator()
        while let argument = args.next() {
            switch argument {
            case "--usb", "--ble":
                let mode: ConnectionMode = argument == "--usb" ? .usb : .ble
                if let connection, connection != mode { throw ArgumentError("Choose either --usb or --ble.") }
                connection = mode
            case "--port", "-p":
                guard let path = args.next(), path.hasPrefix("/dev/") else {
                    throw ArgumentError("Expected a /dev/ serial port.")
                }
                port = path
            case "--config", "-c":
                guard let path = args.next(), !path.isEmpty, !path.hasPrefix("-") else {
                    throw ArgumentError("Expected the path to config.conf.")
                }
                configURL = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
            case "--background": background = true
            case "--verbose", "-v": verbose = true
            default:
                // Launch Services may add its own single-dash flags.
                if argument.hasPrefix("--") { throw ArgumentError("Unknown option \(argument)") }
            }
        }
    }

    private struct ArgumentError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
