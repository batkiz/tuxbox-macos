import Darwin
import Foundation

public final class USBTransport: TourBoxTransport {
    public weak var delegate: TourBoxTransportDelegate?
    public private(set) var state: TransportState = .stopped { didSet { delegate?.transport(self, didChange: state) } }

    private let configuredPath: String?
    private let queue = DispatchQueue(label: "com.tuxbox.usb")
    private var pollTimer: DispatchSourceTimer?
    private var readSource: DispatchSourceRead?
    private var descriptor: Int32 = -1

    public init(path: String? = nil) {
        configuredPath = path
    }

    public func start() {
        guard pollTimer == nil else { return }
        state = .searching
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2)
        timer.setEventHandler { [weak self] in self?.discover() }
        pollTimer = timer
        timer.resume()
    }

    public func stop() {
        pollTimer?.cancel()
        pollTimer = nil
        closePort()
        state = .stopped
    }

    public func sendHaptics(_ config: HapticConfig) {
        let message = HapticMessageBuilder.message(for: config)
        queue.async { [weak self] in
            guard let self, self.descriptor >= 0 else { return }
            message.withUnsafeBytes { buffer in
                _ = Darwin.write(self.descriptor, buffer.baseAddress, buffer.count)
            }
        }
    }

    private func discover() {
        guard descriptor < 0 else { return }
        let path: String?
        if let configuredPath, !configuredPath.isEmpty {
            path = configuredPath
        } else {
            path = (try? FileManager.default.contentsOfDirectory(atPath: "/dev"))?
                .filter { $0.hasPrefix("cu.usbmodem") }
                .sorted()
                .first
                .map { "/dev/\($0)" }
        }
        guard let path else {
            if state != .searching { state = .searching }
            return
        }
        openPort(path)
    }

    private func openPort(_ path: String) {
        state = .connecting(path)
        let fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            state = .failed(String(cString: strerror(errno)))
            return
        }
        var options = termios()
        guard tcgetattr(fd, &options) == 0 else {
            Darwin.close(fd)
            state = .failed("Could not read serial settings")
            return
        }
        cfmakeraw(&options)
        _ = cfsetspeed(&options, speed_t(B115200))
        options.c_cflag |= tcflag_t(CLOCAL | CREAD)
        guard tcsetattr(fd, TCSANOW, &options) == 0 else {
            Darwin.close(fd)
            state = .failed("Could not configure serial port")
            return
        }

        descriptor = fd
        TourBoxProtocol.unlockCommand.withUnsafeBytes { buffer in
            _ = Darwin.write(fd, buffer.baseAddress, buffer.count)
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.setCancelHandler { Darwin.close(fd) }
        readSource = source
        source.resume()
        state = .connected(path)
    }

    private func readAvailable() {
        guard descriptor >= 0 else { return }
        var buffer = [UInt8](repeating: 0, count: 256)
        let count = Darwin.read(descriptor, &buffer, buffer.count)
        if count > 0 {
            for byte in buffer.prefix(count) { delegate?.transport(self, didReceive: byte) }
        } else if count == 0 || errno != EAGAIN {
            closePort()
            state = .searching
        }
    }

    private func closePort() {
        readSource?.cancel()
        readSource = nil
        descriptor = -1
    }

    deinit { stop() }
}
