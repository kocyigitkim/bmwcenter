import Foundation

public struct HsfzVehicle: Sendable, Equatable, Identifiable {
    public let host: String
    public let vin: String?
    public let mac: String?
    public var id: String { host }
}

/// UDP 6811 vehicle identification.
public enum HsfzDiscovery {
    public static let port: UInt16 = 6811

    /// With `host`, asks that address only; otherwise broadcasts on every link-local (169.254.x.x) interface.
    public static func discover(host: String? = nil, port: UInt16 = HsfzDiscovery.port, timeout: TimeInterval = 1.5) async -> [HsfzVehicle] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: search(host, port, timeout)) }
        }
    }

    static func parse(_ payload: [UInt8], host: String) -> HsfzVehicle {
        let text = String(decoding: payload, as: UTF8.self)
        return HsfzVehicle(host: host, vin: text.firstMatch(of: /BMWVIN([A-Z0-9]{17})/).map { String($0.1) },
                           mac: text.firstMatch(of: /BMWMAC([0-9A-F]{12})/).map { String($0.1) })
    }

    private struct Route {
        let local: String?
        let destinations: [String]
    }

    private static func linkLocalRoutes() -> [Route] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var routes: [Route] = []
        var next = list
        while let entry = next {
            next = entry.pointee.ifa_next
            guard entry.pointee.ifa_flags & UInt32(IFF_UP) != 0, let address = text(entry.pointee.ifa_addr),
                  address.hasPrefix("169.254.") else { continue }
            routes.append(Route(local: address, destinations: [text(entry.pointee.ifa_dstaddr) ?? "169.254.255.255", "255.255.255.255"]))
        }
        return routes
    }

    private static func text(_ pointer: UnsafeMutablePointer<sockaddr>?) -> String? {
        guard let pointer, pointer.pointee.sa_family == sa_family_t(AF_INET) else { return nil }
        return pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { String(cString: inet_ntoa($0.pointee.sin_addr)) }
    }

    private static func socketAddress(_ host: String?, _ port: UInt16) -> sockaddr_in {
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        if let host { a.sin_addr.s_addr = inet_addr(host) }
        return a
    }

    private static func search(_ host: String?, _ port: UInt16, _ timeout: TimeInterval) -> [HsfzVehicle] {
        let routes = host.map { [Route(local: nil, destinations: [$0])] } ?? linkLocalRoutes()
        let request = [UInt8](HSFZFrame.encode(HSFZFrame.identification, []))
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        var sockets: [pollfd] = []
        defer { sockets.forEach { close($0.fd) } }
        for route in routes {
            let fd = socket(AF_INET, SOCK_DGRAM, 0)
            guard fd >= 0 else { continue }
            sockets.append(pollfd(fd: fd, events: Int16(POLLIN), revents: 0))
            var yes: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
            // Binding to the interface address picks the cable for 255.255.255.255.
            var local = socketAddress(route.local, 0)
            _ = withUnsafePointer(to: &local) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) } }
            for destination in route.destinations {
                var to = socketAddress(destination, port)
                _ = withUnsafePointer(to: &to) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, request, request.count, 0, $0, size) } }
            }
        }
        var found: [HsfzVehicle] = []
        let deadline = Date().addingTimeInterval(timeout)
        while !sockets.isEmpty, deadline.timeIntervalSinceNow > 0 {
            guard poll(&sockets, nfds_t(sockets.count), Int32(deadline.timeIntervalSinceNow * 1000) + 1) > 0 else { break }
            for s in sockets where s.revents & Int16(POLLIN) != 0 {
                var bytes = [UInt8](repeating: 0, count: 512)
                var from = sockaddr_in()
                var length = size
                let n = withUnsafeMutablePointer(to: &from) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(s.fd, &bytes, bytes.count, 0, $0, &length) }
                }
                guard n >= 6 else { continue }
                var buffer = Array(bytes[0..<n])
                // An empty payload is our own broadcast coming back.
                guard let frame = HSFZFrame.decode(&buffer), frame.control == HSFZFrame.identification, !frame.payload.isEmpty else { continue }
                let vehicle = parse(frame.payload, host: String(cString: inet_ntoa(from.sin_addr)))
                if !found.contains(where: { $0.host == vehicle.host }) { found.append(vehicle) }
            }
            // A manual host has one answer.
            if host != nil, !found.isEmpty { break }
        }
        return found
    }
}
