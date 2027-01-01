import DiagTransport
import Foundation
import Network

/// HSFZ gateway: TCP diagnostics plus the UDP discovery responder.
public final class HSFZServer: @unchecked Sendable {
    private let simulator: ECUSimulator
    private let host: String
    private var tcp: TCPServer?
    private var udp: DispatchSourceRead?

    public init(simulator: ECUSimulator, host: String = "127.0.0.1") {
        self.simulator = simulator
        self.host = host
    }

    /// Port 0 picks a free one; returns the bound ports.
    @discardableResult
    public func start(port: UInt16 = 6801, discoveryPort: UInt16 = 6811) async throws -> (tcp: UInt16, udp: UInt16) {
        let server = try TCPServer(host: host, port: port)
        tcp = server
        let simulator = simulator
        let bound = try await server.start { connection, stream in
            var buffer: [UInt8] = []
            for await data in stream {
                buffer += data
                // A length this large is garbage, not a diagnostic frame.
                if buffer.count > 70_000 { return }
                while let frame = HSFZFrame.decode(&buffer) {
                    switch frame.control {
                    case HSFZFrame.aliveCheck:
                        await connection.sendData(HSFZFrame.encode(HSFZFrame.aliveCheck, [0x00, HSFZFrame.tester]))
                    case HSFZFrame.diagnostic where frame.payload.count >= 3:
                        let source = frame.payload[0], target = frame.payload[1]
                        await connection.sendData(HSFZFrame.encode(HSFZFrame.acknowledge, frame.payload))
                        guard let replies = await simulator.handle(target: target, Array(frame.payload.dropFirst(2))) else { return }
                        let from = target == ECUSimulator.functional ? ECUSimulator.dme : target
                        for (i, reply) in replies.enumerated() {
                            if i > 0 { try? await Task.sleep(for: .milliseconds(50)) }
                            await connection.sendData(HSFZFrame.encode(HSFZFrame.diagnostic, [from, source] + reply))
                        }
                    default:
                        await connection.sendData(HSFZFrame.encode(HSFZFrame.wrongControl, []))
                    }
                }
            }
        }
        return (bound, try startDiscovery(port: discoveryPort))
    }

    public static var identificationReply: Data {
        HSFZFrame.encode(HSFZFrame.identification, Array("DIAGADR10BMWMAC001A37000001BMWVIN\(ECUSimulator.vin)".utf8))
    }

    /// BSD socket: it also receives broadcasts when bound to 0.0.0.0.
    private func startDiscovery(port: UInt16) throws -> UInt16 {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr(host == "localhost" ? "127.0.0.1" : host)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) == 0 && getsockname(fd, $0, &size) == 0 }
        }
        guard fd >= 0, ok else {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            close(fd)
            throw POSIXError(code)
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "ecusim.udp"))
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 512)
            var peer = sockaddr_storage()
            var peerSize = socklen_t(MemoryLayout<sockaddr_storage>.size)
            withUnsafeMutablePointer(to: &peer) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { from in
                    let n = recvfrom(fd, &buffer, buffer.count, 0, from, &peerSize)
                    guard n >= 6 else { return }
                    var request = Array(buffer[0..<n])
                    guard HSFZFrame.decode(&request)?.control == HSFZFrame.identification else { return }
                    let reply = [UInt8](Self.identificationReply)
                    _ = sendto(fd, reply, reply.count, 0, from, peerSize)
                }
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        udp = source
        return UInt16(bigEndian: address.sin_port)
    }

    public func stop() {
        tcp?.stop()
        udp?.cancel()
        udp = nil
    }
}
