import Foundation

/// Sends and receives nearby unlock packets. The app uses UDP and tests use memory.
public protocol NearbyUnlockCarrying: AnyObject {
    /// Starts listening. `onPacket` runs off the main thread.
    func open(onPacket: @escaping @Sendable (Data) -> Void) throws
    /// Follows networks that appeared or went away, such as when a Mac wakes.
    func refresh()
    /// Sends one packet to everything on each connected network.
    func send(_ packet: Data) throws
    func close()
}

/// UDP multicast, plus broadcast for routers that drop multicast.
///
/// Nothing is sent to a named device, so devices need no pairing and don't learn
/// each other's addresses. Packets never leave the local network.
public final class NearbyUnlockSocket: NearbyUnlockCarrying, @unchecked Sendable {
    public struct Interface: Hashable, Sendable {
        let address: UInt32
        let broadcast: UInt32?

        public init(address: UInt32, broadcast: UInt32?) {
            self.address = address
            self.broadcast = broadcast
        }
    }

    public struct SocketError: Error, Equatable {
        public let code: Int32
        /// macOS answers this when the person hasn't allowed Curfew on the
        /// local network. It has no other way to tell.
        public var isBlocked: Bool {
            code == EHOSTUNREACH
        }
    }

    public static let port: UInt16 = 47823
    /// 239.255.71.23, from the range kept for private use inside one network.
    static let group: UInt32 = 0xEFFF_4717

    private let port: UInt16
    private let interfaces: () -> [Interface]
    private let queue = DispatchQueue(label: "studio.hypertext.curfew.nearby-unlock")
    private var source: DispatchSourceRead?
    private var descriptor: Int32 = -1
    private var joined: Set<Interface> = []

    public init(
        port: UInt16 = NearbyUnlockSocket.port,
        interfaces: @escaping () -> [Interface] = NearbyUnlockSocket.localInterfaces
    ) {
        self.port = port
        self.interfaces = interfaces
    }

    deinit { close() }

    public func open(onPacket: @escaping @Sendable (Data) -> Void) throws {
        close()
        let socket = socket(AF_INET, SOCK_DGRAM, 0)
        guard socket >= 0 else { throw SocketError(code: errno) }
        do {
            // Curfew and Curfew Dev can run on one Mac.
            try set(socket, SOL_SOCKET, SO_REUSEADDR, Int32(1))
            try set(socket, SOL_SOCKET, SO_REUSEPORT, Int32(1))
            try set(socket, SOL_SOCKET, SO_BROADCAST, Int32(1))
            try set(socket, Int32(IPPROTO_IP), IP_MULTICAST_TTL, UInt8(1))
            guard fcntl(socket, F_SETFL, O_NONBLOCK) == 0 else { throw SocketError(code: errno) }
            var address = Self.socketAddress(INADDR_ANY, port: port)
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0 else { throw SocketError(code: errno) }
        } catch {
            _ = Self.closeDescriptor(socket)
            throw error
        }
        descriptor = socket
        joinNewInterfaces(interfaces())
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        source.setEventHandler { Self.drain(socket, onPacket: onPacket) }
        source.setCancelHandler { _ = Self.closeDescriptor(socket) }
        source.resume()
        self.source = source
    }

    public func refresh() {
        guard descriptor >= 0 else { return }
        joinNewInterfaces(interfaces())
    }

    public func send(_ packet: Data) throws {
        guard descriptor >= 0 else { throw SocketError(code: ENOTCONN) }
        let current = interfaces()
        joinNewInterfaces(current)
        var failure: SocketError?
        var delivered = false
        for interface in current {
            var source = in_addr(s_addr: interface.address.bigEndian)
            _ = setsockopt(
                descriptor, Int32(IPPROTO_IP), IP_MULTICAST_IF,
                &source, socklen_t(MemoryLayout<in_addr>.size)
            )
            for destination in [Self.group, interface.broadcast].compactMap(\.self) {
                if let error = transmit(packet, to: destination) {
                    failure = error
                } else {
                    delivered = true
                }
            }
        }
        if !delivered, let failure { throw failure }
    }

    public func close() {
        // The cancel handler closes the descriptor after the last read.
        source?.cancel()
        source = nil
        descriptor = -1
        joined = []
    }

    private func joinNewInterfaces(_ current: [Interface]) {
        joined.formIntersection(current)
        for interface in current where !joined.contains(interface) {
            var membership = ip_mreq(
                imr_multiaddr: in_addr(s_addr: Self.group.bigEndian),
                imr_interface: in_addr(s_addr: interface.address.bigEndian)
            )
            let result = setsockopt(
                descriptor, Int32(IPPROTO_IP), IP_ADD_MEMBERSHIP,
                &membership, socklen_t(MemoryLayout<ip_mreq>.size)
            )
            if result == 0 || errno == EADDRINUSE {
                joined.insert(interface)
            }
        }
    }

    private func transmit(_ packet: Data, to destination: UInt32) -> SocketError? {
        var address = Self.socketAddress(destination, port: port)
        let sent = packet.withUnsafeBytes { bytes in
            withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(
                        descriptor, bytes.baseAddress, bytes.count, 0,
                        $0, socklen_t(MemoryLayout<sockaddr_in>.size)
                    )
                }
            }
        }
        return sent == packet.count ? nil : SocketError(code: errno)
    }

    private func set(
        _ socket: Int32, _ level: Int32, _ name: Int32, _ value: some BitwiseCopyable
    ) throws {
        var value = value
        let size = socklen_t(MemoryLayout.size(ofValue: value))
        guard setsockopt(socket, level, name, &value, size) == 0
        else { throw SocketError(code: errno) }
    }

    /// Reads a bounded number of packets, so a flood can't hold the queue.
    private static func drain(_ socket: Int32, onPacket: (Data) -> Void) {
        var buffer = [UInt8](repeating: 0, count: NearbyUnlockPacket.size + 1)
        for _ in 0 ..< 32 {
            let count = recv(socket, &buffer, buffer.count, 0)
            guard count >= 0 else { return }
            if count == NearbyUnlockPacket.size {
                onPacket(Data(buffer[0 ..< count]))
            }
        }
    }

    private static func closeDescriptor(_ descriptor: Int32) -> Int32 {
        #if canImport(Darwin)
            Darwin.close(descriptor)
        #else
            Glibc.close(descriptor)
        #endif
    }

    private static func socketAddress(_ address: UInt32, port: UInt16) -> sockaddr_in {
        var result = sockaddr_in()
        result.sin_family = sa_family_t(AF_INET)
        result.sin_port = port.bigEndian
        result.sin_addr = in_addr(s_addr: address.bigEndian)
        return result
    }

    /// Every connected Wi-Fi or Ethernet address. VPN tunnels are left out: they
    /// are point-to-point links and reach other people's networks.
    public static func localInterfaces() -> [Interface] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var interfaces: [Interface] = []
        var next = list
        while let entry = next?.pointee {
            next = entry.ifa_next
            let flags = Int32(truncatingIfNeeded: entry.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_BROADCAST != 0,
                  flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  let address = ipv4(entry.ifa_addr),
                  let mask = ipv4(entry.ifa_netmask, checksFamily: false)
            else { continue }
            interfaces.append(Interface(address: address, broadcast: address | ~mask))
        }
        return interfaces
    }

    /// Darwin leaves the family of a netmask unset.
    private static func ipv4(
        _ address: UnsafeMutablePointer<sockaddr>?, checksFamily: Bool = true
    ) -> UInt32? {
        guard let address,
              !checksFamily || address.pointee.sa_family == sa_family_t(AF_INET)
        else { return nil }
        return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
            UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
        }
    }
}
