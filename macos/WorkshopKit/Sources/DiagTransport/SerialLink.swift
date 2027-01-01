import Darwin
import Foundation

/// USB serial adapters and Bluetooth SPP devices exposed as `/dev/cu.*`.
public actor SerialLink: ByteLink {
    public let name: String
    public let lineEnding = "\r"
    private let path: String
    private let baud: Int
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?

    public init(path: String, baud: Int = 115_200) {
        self.path = path
        self.baud = baud
        name = (path as NSString).lastPathComponent
    }

    public static func availablePorts() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? [])
            .filter { $0.hasPrefix("cu.") }.sorted().map { "/dev/" + $0 }
    }

    public func open() async throws -> AsyncStream<Data> {
        close()
        let handle = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard handle >= 0 else { throw Self.posixError() }
        var options = termios()
        guard tcgetattr(handle, &options) == 0 else {
            Darwin.close(handle)
            throw Self.posixError()
        }
        cfmakeraw(&options)
        options.c_cflag |= tcflag_t(CLOCAL | CREAD)
        cfsetspeed(&options, speed_t(baud))
        guard tcsetattr(handle, TCSANOW, &options) == 0 else {
            Darwin.close(handle)
            throw Self.posixError()
        }
        tcflush(handle, TCIOFLUSH)
        fd = handle

        let (stream, output) = AsyncStream.makeStream(of: Data.self)
        let source = DispatchSource.makeReadSource(fileDescriptor: handle, queue: DispatchQueue(label: "workshop.serial"))
        source.setEventHandler { [weak source] in
            var bytes = [UInt8](repeating: 0, count: 1024)
            let n = Darwin.read(handle, &bytes, bytes.count)
            if n > 0 {
                output.yield(Data(bytes[0..<n]))
            } else if n == 0 || errno != EAGAIN {
                source?.cancel() // unplugged
            }
        }
        source.setCancelHandler {
            Darwin.close(handle)
            output.finish()
        }
        source.resume()
        self.source = source
        return stream
    }

    public func write(_ data: Data) async throws {
        guard let source, !source.isCancelled else { throw LinkError.disconnected }
        var offset = 0
        while offset < data.count {
            let n = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress! + offset, data.count - offset) }
            if n > 0 {
                offset += n
            } else if errno == EAGAIN {
                try await Task.sleep(for: .milliseconds(5))
            } else {
                throw Self.posixError()
            }
        }
    }

    public func close() {
        source?.cancel() // closes the descriptor
        source = nil
        fd = -1
    }

    private static func posixError() -> LinkError { .io(String(cString: strerror(errno))) }
}
