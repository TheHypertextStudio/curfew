import Foundation

/// When a Mac sends nearby packets. The times follow the clock and the schedule
/// and not the unlock, so they don't show when someone woke up.
public struct NearbyUnlockSchedule: Equatable, Sendable {
    /// How long a device keeps offering an unlock to ones that are asleep.
    public static let offerDuration: TimeInterval = 2 * 60 * 60
    static let clockMark: TimeInterval = 30 * 60

    /// When the scheduled night ended, if there was one.
    public var morningStartedAt: Date?
    /// Whether the morning screen is up.
    public var isMorningScreenUp: Bool

    public init(morningStartedAt: Date?, isMorningScreenUp: Bool) {
        self.morningStartedAt = morningStartedAt
        self.isMorningScreenUp = isMorningScreenUp
    }

    /// An unlock is offered until the first half-hour mark at least two hours later.
    static func offerEnds(releasedAt: Date) -> Date {
        let earliest = releasedAt.timeIntervalSinceReferenceDate + offerDuration
        return Date(timeIntervalSinceReferenceDate: (earliest / clockMark).rounded(.up) * clockMark)
    }

    func sends(at now: Date, offerEnds: Date?) -> Bool {
        if isMorningScreenUp { return true }
        if let offerEnds, now < offerEnds { return true }
        guard let morningStartedAt else { return false }
        return now >= morningStartedAt && now < Self.offerEnds(releasedAt: morningStartedAt)
    }
}

/// Offers this account's latest morning unlock to devices on the same network and
/// reports what they offer. It only carries sealed records: the caller decides
/// whether a record counts.
@MainActor
public final class NearbyUnlockLink {
    /// Seconds between packets. An uneven rhythm hides where one device's
    /// packets start to carry an unlock.
    static let interval = 2.0 ... 4.0
    /// Devices repeat a record for hours, and checking one can ask the account service.
    static let retryInterval: TimeInterval = 30

    // `deinit` hops onto `@MainActor` to call `close()`; no other nonisolated access exists.
    private nonisolated(unsafe) let carrier: any NearbyUnlockCarrying
    private let now: () -> Date
    private var accountRootKey: Data?
    private var offer: (record: Data, ends: Date)?
    private var sendingTask: Task<Void, Never>?
    private var onRecord: ((Data) -> Void)?
    private var tried: [Data: Date] = [:]
    private var generation = 0
    private var isListening = false
    /// Whether macOS refuses Curfew on the local network.
    public private(set) var isBlocked = false
    public var schedule = NearbyUnlockSchedule(morningStartedAt: nil, isMorningScreenUp: false)

    public init(
        carrier: any NearbyUnlockCarrying = NearbyUnlockSocket(),
        now: @escaping () -> Date = Date.init
    ) {
        self.carrier = carrier
        self.now = now
    }

    deinit {
        sendingTask?.cancel()
        let closingCarrier = carrier
        Task { @MainActor in closingCarrier.close() }
    }

    public var isRunning: Bool {
        accountRootKey != nil
    }

    /// `onRecord` gets records sealed with this account's key, and a repeated one
    /// again after ``retryInterval``.
    public func start(accountRootKey: Data, onRecord: @escaping (Data) -> Void) {
        stop()
        self.accountRootKey = accountRootKey
        self.onRecord = onRecord
        listen()
        sendingTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(.random(in: Self.interval)))
            }
        }
        // The first packet makes macOS ask for access while the person is there.
        send(.empty)
    }

    public func stop() {
        generation += 1
        sendingTask?.cancel()
        sendingTask = nil
        carrier.close()
        accountRootKey = nil
        onRecord = nil
        offer = nil
        tried = [:]
        isListening = false
        isBlocked = false
    }

    /// Offers `record` at the next turn. A newer unlock replaces an older one.
    public func offer(_ record: Data, releasedAt: Date) {
        guard isRunning else { return }
        let ends = NearbyUnlockSchedule.offerEnds(releasedAt: releasedAt)
        guard ends > now(), offer.map({ $0.ends <= ends }) ?? true else { return }
        offer = (record, ends)
    }

    func tick() {
        if let offer, offer.ends <= now() {
            self.offer = nil
        }
        if !isListening {
            listen()
        }
        // While macOS blocks Curfew, an empty packet finds out when that ends.
        guard isBlocked || schedule.sends(at: now(), offerEnds: offer?.ends) else {
            carrier.refresh()
            return
        }
        send(offer.map { .record($0.record) } ?? .empty)
    }

    private func listen() {
        guard let accountRootKey else { return }
        generation += 1
        let current = generation
        let opened: Void? = try? carrier.open { [weak self] packet in
            // Anything not sealed for this account stops here, off the main thread.
            guard case .record(let record)? = NearbyUnlockPacket.open(
                packet, accountRootKey: accountRootKey
            ) else { return }
            Task { @MainActor [weak self] in
                guard let self, current == generation else { return }
                receive(record)
            }
        }
        isListening = opened != nil
    }

    private func receive(_ record: Data) {
        let time = now()
        tried = tried.filter { abs($0.value.timeIntervalSince(time)) < Self.retryInterval }
        guard tried[record] == nil else { return }
        tried[record] = time
        onRecord?(record)
    }

    private func send(_ content: NearbyUnlockPacket.Content) {
        guard let accountRootKey,
              let packet = try? NearbyUnlockPacket.seal(content, accountRootKey: accountRootKey)
        else { return }
        do {
            try carrier.send(packet)
            // Packets sent here before the person allowed it never arrived, so listen afresh.
            if isBlocked {
                isBlocked = false
                listen()
            }
        } catch let error as NearbyUnlockSocket.SocketError {
            isBlocked = error.isBlocked
        } catch {}
    }
}
