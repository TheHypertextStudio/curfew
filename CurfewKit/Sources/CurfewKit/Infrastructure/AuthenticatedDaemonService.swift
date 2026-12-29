import Foundation

/// Serializes authenticated mutations and policy application. Network discovery
/// runs separately so a coordinator outage cannot stall local XPC replies.
/// All mutable state is serialized on `queue`.
public final class AuthenticatedDaemonService: NSObject, CurfewDaemonXPCProtocol,
    NSXPCListenerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "studio.hypertext.curfew.daemon.state")
    private let discoveryQueue = DispatchQueue(label: "studio.hypertext.curfew.daemon.discovery")
    private let store: PrivilegedDaemonStateStore
    private let persistenceError: NSError?
    private var control: AuthenticatedDaemonControl
    private var timer: DispatchSourceTimer?
    private var discoveryInFlight = false
    private var shutdownIssued = false
    private let readExternal: (AuthenticatedDaemonControl, Date) -> LockoutDeadlineRecord?
    private let evaluate: (PrivilegedDaemonStatus, Date, Bool, TimeInterval) -> Bool
    private let clock: () -> Date
    private var heartbeatClock = DaemonHeartbeatClock()
    private let discover: () -> Void
    private let sunriseScheduler: SunriseWakeScheduler?
    private let sunriseOwner: String
    private let sunriseNow: () -> Date
    private let sunriseOnExternalPower: () -> Bool
    private let shouldHandOff: (_ lockoutActive: Bool) -> Bool
    private let handOff: () -> Void

    public init(
        store: PrivilegedDaemonStateStore = PrivilegedDaemonStateStore(),
        readExternal: @escaping (AuthenticatedDaemonControl, Date) -> LockoutDeadlineRecord?,
        evaluate: @escaping (PrivilegedDaemonStatus, Date, Bool, TimeInterval) -> Bool,
        discover: @escaping () -> Void,
        clock: @escaping () -> Date = Date.init,
        sunriseScheduler: SunriseWakeScheduler? = nil,
        sunriseOwner: String = CurfewFlavor.current.daemonLabel + ".sunrise",
        sunriseNow: @escaping () -> Date = Date.init,
        sunriseOnExternalPower: @escaping () -> Bool = { false },
        shouldHandOff: @escaping (_ lockoutActive: Bool) -> Bool = { _ in false },
        handOff: @escaping () -> Void = {}
    ) {
        self.store = store
        do {
            self.control = try store.loadControl() ?? AuthenticatedDaemonControl()
            self.persistenceError = nil
        } catch {
            // Keep independent file and signed-remote authority operational,
            // but never overwrite damaged authenticated state or acknowledge
            // a mutation that could not retain its release tombstones.
            self.control = AuthenticatedDaemonControl()
            self.persistenceError = error as NSError
            NSLog("Curfew authenticated daemon storage unavailable: %@", error.localizedDescription)
        }
        self.readExternal = readExternal
        self.evaluate = evaluate
        self.discover = discover
        self.clock = clock
        self.sunriseScheduler = sunriseScheduler
        self.sunriseOwner = sunriseOwner
        self.sunriseNow = sunriseNow
        self.sunriseOnExternalPower = sunriseOnExternalPower
        self.shouldHandOff = shouldHandOff
        self.handOff = handOff
        super.init()
    }

    public func evaluateNow() async -> PrivilegedDaemonStatus {
        await withCheckedContinuation { continuation in
            queue.async {
                let now = self.clock()
                self.evaluatePolicy(now: now)
                continuation.resume(returning: self.currentStatus(now: now))
            }
        }
    }

    public func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 15)
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.resume()
    }

    /// Runs one timer pass on demand.
    public func tickNow() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.tick()
                // Let a discovery this pass started finish before returning.
                self.discoveryQueue.async { continuation.resume() }
            }
        }
    }

    private func tick() {
        evaluatePolicy(now: clock())
        guard !discoveryInFlight, !handOffIfReplaced() else { return }
        discoveryInFlight = true
        discoveryQueue.async {
            self.discover()
            self.queue.async {
                self.discoveryInFlight = false
                self.evaluatePolicy(now: self.clock())
            }
        }
    }

    /// Runs on the state queue between discovery passes, so no write is half
    /// applied when the process exits. A pending shutdown stays with the process
    /// that remembers it and can still cancel it.
    private func handOffIfReplaced() -> Bool {
        guard !shutdownIssued,
              shouldHandOff(currentStatus(now: clock()).activeRecord != nil)
        else { return false }
        timer?.cancel()
        handOff()
        return true
    }

    public func listener(
        _: NSXPCListener,
        shouldAcceptNewConnection connection: NSXPCConnection
    ) -> Bool {
        guard let identity = DaemonSigningIdentity.current else { return false }
        connection.setCodeSigningRequirement(identity.clientRequirement)
        connection.exportedInterface = NSXPCInterface(with: CurfewDaemonXPCProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    public func armLockout(_ request: Data, reply: @escaping (Data?, NSError?) -> Void) {
        mutate(reply: reply, refreshesHeartbeat: true) { control, _, now in
            try control.arm(
                Self.decoder.decode(LockoutDeadlineRecord.self, from: request),
                now: now
            )
        }
    }

    public func heartbeat(_ request: Data, reply: @escaping (Data?, NSError?) -> Void) {
        mutate(reply: reply, refreshesHeartbeat: true) { control, external, now in
            let heartbeat = try Self.decoder.decode(PrivilegedHeartbeatRequest.self, from: request)
            try control.heartbeat(lockoutID: heartbeat.lockoutID, external: external, now: now)
        }
    }

    public func completeLockout(
        _ request: Data,
        reason: String,
        reply: @escaping (Data?, NSError?) -> Void
    ) {
        mutate(reply: reply) { control, external, now in
            let request = try Self.decoder.decode(PrivilegedHeartbeatRequest.self, from: request)
            guard let reason = PrivilegedCompletionReason(rawValue: reason) else {
                throw PrivilegedEnforcementError.invalidDeadline
            }
            try control.complete(
                lockoutID: request.lockoutID,
                reason: reason,
                now: now,
                external: external
            )
        }
    }

    public func status(reply: @escaping (Data?, NSError?) -> Void) {
        queue.async {
            do {
                if let error = self.persistenceError {
                    throw error
                }
                try reply(Self.encoder.encode(self.currentStatus(now: self.clock())), nil)
            } catch { reply(nil, Self.nsError(error)) }
        }
    }

    public func prepareForUninstall(reply: @escaping (Data?, NSError?) -> Void) {
        queue.async {
            do {
                if let error = self.persistenceError {
                    throw error
                }
                let now = self.clock()
                try self.control.prepareForUninstall(
                    external: self.readExternal(self.control, now),
                    now: now
                )
                if let scheduler = self.sunriseScheduler {
                    try self.cancelSunriseWake(using: scheduler)
                }
                try self.store.clear()
                try reply(Self.encoder.encode(self.currentStatus(now: now)), nil)
            } catch { reply(nil, Self.nsError(error)) }
        }
    }

    private func mutate(
        reply: @escaping (Data?, NSError?) -> Void,
        refreshesHeartbeat: Bool = false,
        operation: @escaping (
            inout AuthenticatedDaemonControl,
            LockoutDeadlineRecord?,
            Date
        ) throws -> Void
    ) {
        queue.async {
            do {
                if let error = self.persistenceError {
                    throw error
                }
                let now = self.clock()
                let external = self.readExternal(self.control, now)
                var candidate = self.control
                try operation(&candidate, external, now)
                // Commit authority and release tombstones before acknowledging.
                try self.store.saveControl(candidate)
                self.control = candidate
                if refreshesHeartbeat {
                    self.heartbeatClock = DaemonHeartbeatClock()
                }
                self.evaluatePolicy(now: now)
                try reply(Self.encoder.encode(self.currentStatus(now: now)), nil)
            } catch { reply(nil, Self.nsError(error)) }
        }
    }

    private func currentStatus(now: Date) -> PrivilegedDaemonStatus {
        control.status(
            external: readExternal(control, now),
            shutdownIssued: shutdownIssued,
            now: now
        )
    }

    private func evaluatePolicy(now: Date) {
        let status = currentStatus(now: now)
        shutdownIssued = evaluate(
            status, now, control.usesAuthenticatedHeartbeat(for: status.activeRecord, now: now),
            heartbeatClock.age(of: status.lastHeartbeatAt, at: now)
        )
    }

    private static func nsError(_ error: Error) -> NSError {
        guard let enforcement = error as? PrivilegedEnforcementError
        else { return error as NSError }
        return NSError(
            domain: "studio.hypertext.curfew.daemon",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: enforcement.rawValue]
        )
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

extension AuthenticatedDaemonService {
    public func replaceSunriseWakePlan(
        _ request: Data, reply: @escaping (Data?, NSError?) -> Void
    ) {
        queue.async {
            do {
                if let error = self.persistenceError {
                    throw error
                }
                guard let scheduler = self.sunriseScheduler else { throw Self.sunriseUnavailable }
                let now = self.sunriseNow()
                let plan = try self.authorizedSunrisePlan(request, now: now)
                _ = try scheduler.reconcile(
                    desired: plan, authorizedPlan: plan,
                    onExternalPower: self.sunriseOnExternalPower(), now: now
                )
                try reply(Self.encoder.encode(plan), nil)
            } catch { reply(nil, Self.nsError(error)) }
        }
    }

    public func cancelSunriseWakePlan(reply: @escaping (Data?, NSError?) -> Void) {
        queue.async {
            do {
                guard let scheduler = self.sunriseScheduler else { throw Self.sunriseUnavailable }
                try self.cancelSunriseWake(using: scheduler)
                try reply(Self.encoder.encode(true), nil)
            } catch { reply(nil, Self.nsError(error)) }
        }
    }

    /// The signature-pinned local caller supplies a presentation occurrence.
    /// Validate its bounded wake window without consulting restriction authority.
    private func authorizedSunrisePlan(_ request: Data, now: Date) throws -> SunriseWakePlan {
        guard request.count <= 4096 else { throw SunriseWakeScheduler.Rejection.unauthorizedPlan }
        let requested = try Self.decoder.decode(SunriseWakePlan.self, from: request)
        guard requested.owner == sunriseOwner,
              now.timeIntervalSince1970.isFinite,
              requested.wakeAt.timeIntervalSince1970.isFinite,
              requested.holdUntil.timeIntervalSince1970.isFinite,
              requested.wakeAt > now
        else { throw SunriseWakeScheduler.Rejection.unauthorizedPlan }
        let interval = requested.holdUntil.timeIntervalSince(requested.wakeAt)
        let lead = (interval - 300) / 60
        guard (300 ... 3900).contains(interval),
              lead.isFinite, (0 ... 60).contains(lead), lead.rounded() == lead else {
            throw SunriseWakePlanner.ValidationError.invalidLeadMinutes
        }
        // Battery eligibility remains in reconciliation so a battery transition
        // can cancel an existing AC-only owned event before rejecting replacement.
        return requested
    }

    private func cancelSunriseWake(using scheduler: SunriseWakeScheduler) throws {
        _ = try scheduler.reconcile(
            desired: nil, authorizedPlan: nil,
            onExternalPower: sunriseOnExternalPower(), now: sunriseNow()
        )
    }

    private static var sunriseUnavailable: NSError {
        NSError(
            domain: "studio.hypertext.curfew.daemon.sunrise", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Sunrise helper scheduling is unavailable."]
        )
    }
}
