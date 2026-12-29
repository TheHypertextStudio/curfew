@testable import CurfewKit
import Foundation
import Testing

/// Samples from curfew-protocols that Curfew for Android tests against too.
private struct NearbyUnlockSamples: Decodable {
    struct Case: Decodable {
        let id: String
        let packet: String
        let opens: String
        let record: String?
    }

    let accountRootKey: String
    let cases: [Case]

    static func load() throws -> Self {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/nearby-unlock.json")
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    func rootKey() throws -> Data {
        try decode(accountRootKey)
    }

    func packet(_ id: String) throws -> Data {
        try decode(#require(cases.first { $0.id == id }).packet)
    }

    func record(_ id: String) throws -> Data {
        try Data(#require(cases.first { $0.id == id }?.record).utf8)
    }

    func decode(_ value: String) throws -> Data {
        let base64 = value.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padding = String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return try #require(Data(base64Encoded: base64 + padding))
    }
}

struct NearbyUnlockPacketTests {
    private let samples: NearbyUnlockSamples
    private let rootKey: Data

    init() throws {
        self.samples = try .load()
        self.rootKey = try samples.rootKey()
    }

    @Test("Every sample shared with Android opens as it says")
    func sharedSamplesOpen() throws {
        #expect(samples.cases.count == 10)
        for sample in samples.cases {
            let opened = try NearbyUnlockPacket.open(
                samples.decode(sample.packet), accountRootKey: rootKey
            )
            let expected: NearbyUnlockPacket.Content? = switch sample.opens {
            case "record": try .record(samples.record(sample.id))
            case "empty": .empty
            default: nil
            }
            #expect(opened == expected, "\(sample.id)")
        }
    }

    @Test("The Mac seals the same bytes as the samples")
    func sealingMatchesSamples() throws {
        for id in ["unlock-from-mac", "unlock-from-phone"] {
            let packet = try samples.packet(id)
            #expect(try NearbyUnlockPacket.seal(
                .record(samples.record(id)), accountRootKey: rootKey, nonce: packet.prefix(12)
            ) == packet)
        }
        let empty = try samples.packet("empty")
        #expect(try NearbyUnlockPacket.seal(
            .empty, accountRootKey: rootKey, nonce: empty.prefix(12)
        ) == empty)
    }

    @Test("A packet with an unlock is the size of one without, and never repeats")
    func packetsLookAlike() throws {
        let content = try NearbyUnlockPacket.Content.record(samples.record("unlock-from-mac"))
        let unlock = try NearbyUnlockPacket.seal(content, accountRootKey: rootKey)
        let again = try NearbyUnlockPacket.seal(content, accountRootKey: rootKey)
        let empty = try NearbyUnlockPacket.seal(.empty, accountRootKey: rootKey)
        #expect(unlock.count == NearbyUnlockPacket.size)
        #expect(empty.count == NearbyUnlockPacket.size)
        #expect(unlock != again)
        #expect(unlock.range(of: Data("campaigns".utf8)) == nil)
    }

    @Test("A record that doesn't fit is refused instead of cut")
    func oversizedRecord() throws {
        let largest = Data(repeating: 97, count: NearbyUnlockPacket.maximumRecordBytes)
        let packet = try NearbyUnlockPacket.seal(.record(largest), accountRootKey: rootKey)
        #expect(NearbyUnlockPacket.open(packet, accountRootKey: rootKey) == .record(largest))
        #expect(throws: NearbyUnlockPacket.PacketError.recordTooLarge) {
            try NearbyUnlockPacket.seal(.record(largest + [97]), accountRootKey: rootKey)
        }
    }
}

struct NearbyUnlockScheduleTests {
    private let morning = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("The Mac sends from the end of the night whether or not anyone unlocked it")
    func sendsAllMorning() {
        let schedule = NearbyUnlockSchedule(morningStartedAt: morning, isMorningScreenUp: false)
        #expect(!schedule.sends(at: morning.addingTimeInterval(-1), offerEnds: nil))
        #expect(schedule.sends(at: morning, offerEnds: nil))
        #expect(schedule.sends(at: morning.addingTimeInterval(7199), offerEnds: nil))
        #expect(!schedule.sends(at: morning.addingTimeInterval(9001), offerEnds: nil))
    }

    @Test("It keeps sending while the morning screen is up, however late")
    func sendsWhileLocked() {
        let schedule = NearbyUnlockSchedule(morningStartedAt: nil, isMorningScreenUp: true)
        #expect(schedule.sends(at: morning.addingTimeInterval(36000), offerEnds: nil))
    }

    @Test("Unlocks minutes apart stop being offered at the same clock time")
    func offerEndsOnClockMark() {
        let mark = Date(timeIntervalSinceReferenceDate: 444_445 * 1800)
        let early = NearbyUnlockSchedule.offerEnds(releasedAt: mark.addingTimeInterval(60))
        let late = NearbyUnlockSchedule.offerEnds(releasedAt: mark.addingTimeInterval(1500))
        #expect(early == mark.addingTimeInterval(9000))
        #expect(late == early)
    }
}

/// Every carrier made by one of these hears what the others send, like devices on one Wi-Fi.
private final class FakeWiFi: @unchecked Sendable {
    final class Carrier: NearbyUnlockCarrying {
        let wifi: FakeWiFi
        var onPacket: (@Sendable (Data) -> Void)?

        init(_ wifi: FakeWiFi) {
            self.wifi = wifi
        }

        func open(onPacket: @escaping @Sendable (Data) -> Void) {
            self.onPacket = onPacket
        }

        func send(_ packet: Data) throws {
            if let failure = wifi.failure { throw failure }
            wifi.sent.append(packet)
            for carrier in wifi.carriers {
                carrier.onPacket?(packet)
            }
        }

        func refresh() {}

        func close() {
            onPacket = nil
        }
    }

    var carriers: [Carrier] = []
    var sent: [Data] = []
    var failure: NearbyUnlockSocket.SocketError?

    func carrier() -> Carrier {
        let carrier = Carrier(self)
        carriers.append(carrier)
        return carrier
    }
}

@MainActor
struct NearbyUnlockLinkTests {
    private let samples: NearbyUnlockSamples
    private let rootKey: Data
    private let record: Data
    private let wifi = FakeWiFi()
    private let releasedAt = Date(timeIntervalSinceReferenceDate: 800_000_000)

    init() throws {
        self.samples = try .load()
        self.rootKey = try samples.rootKey()
        self.record = try samples.record("unlock-from-phone")
    }

    @Test("An unlock on one device reaches another on the same network")
    func unlockArrives() async {
        var heard: [Data] = []
        let mac = link(), phone = link()
        mac.start(accountRootKey: rootKey) { heard.append($0) }
        phone.start(accountRootKey: rootKey) { _ in }
        phone.offer(record, releasedAt: releasedAt)
        for _ in 0 ..< 5 {
            phone.tick()
        }
        await settle()
        // The phone repeats it, and the Mac checks it once.
        #expect(heard == [record])
    }

    @Test("Empty packets and other accounts are never passed on")
    func strangersAreIgnored() async {
        var heard: [Data] = []
        let mac = link(), neighbor = link()
        mac.start(accountRootKey: rootKey) { heard.append($0) }
        neighbor.start(accountRootKey: Data(repeating: 9, count: 32)) { _ in }
        neighbor.offer(record, releasedAt: releasedAt)
        neighbor.tick()
        mac.schedule.isMorningScreenUp = true
        mac.tick()
        await settle()
        #expect(heard.isEmpty)
    }

    @Test("An old unlock isn't offered, and a stopped link says nothing")
    func nothingToSay() {
        let mac = link()
        mac.start(accountRootKey: rootKey) { _ in }
        let greeting = wifi.sent.count
        mac.offer(record, releasedAt: releasedAt.addingTimeInterval(-86400))
        mac.tick()
        #expect(wifi.sent.count == greeting)

        mac.offer(record, releasedAt: releasedAt)
        mac.stop()
        mac.tick()
        #expect(wifi.sent.count == greeting)
    }

    @Test("A packet that arrives after sign-out does nothing")
    func lateDelivery() async {
        var heard: [Data] = []
        let mac = link(), phone = link()
        mac.start(accountRootKey: rootKey) { heard.append($0) }
        phone.start(accountRootKey: rootKey) { _ in }
        phone.offer(record, releasedAt: releasedAt)
        phone.tick()
        mac.stop()
        await settle()
        #expect(heard.isEmpty)
    }

    @Test("It knows when macOS blocks the local network, and when that ends")
    func blockedNetwork() {
        wifi.failure = NearbyUnlockSocket.SocketError(code: EHOSTUNREACH)
        let mac = link()
        mac.start(accountRootKey: rootKey) { _ in }
        #expect(mac.isBlocked)

        wifi.failure = nil
        mac.schedule.isMorningScreenUp = true
        mac.tick()
        #expect(!mac.isBlocked)
    }

    @Test("An unlock crosses a real network")
    func realSockets() async throws {
        let interfaces = NearbyUnlockSocket.localInterfaces()
        guard ProcessInfo.processInfo.environment["CURFEW_NEARBY_NETWORK_TESTS"] == "1",
              !interfaces.isEmpty else { return }
        // Not the app's port, so a test never reaches a Curfew that is running nearby.
        let receiver = NearbyUnlockSocket(port: 47824), sender = NearbyUnlockSocket(port: 47824)
        let (packets, continuation) = AsyncStream<Data>.makeStream()
        try receiver.open { continuation.yield($0) }
        try sender.open { _ in }
        let packet = try NearbyUnlockPacket.seal(.record(record), accountRootKey: rootKey)
        try sender.send(packet)
        let received = await packets.first(where: { @Sendable _ in true })
        #expect(received == packet)
        receiver.close()
        sender.close()
    }

    private func link() -> NearbyUnlockLink {
        NearbyUnlockLink(carrier: wifi.carrier(), now: { [releasedAt] in
            releasedAt.addingTimeInterval(5)
        })
    }

    private func settle() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }
}
