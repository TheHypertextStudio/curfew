#if DEBUG
    import CurfewKit
    import Foundation

    /// What a UI test may choose about the `background-enforcement` lock, so it
    /// can reopen Curfew in the middle of one.
    enum AcceptanceLock {
        /// When the demo's lock starts. `CURFEW_ACCEPTANCE_LOCK_DELAY` sets the
        /// seconds after launch. A long delay on a second launch leaves the
        /// stored lock as the only thing that can cover the screen.
        static func start(
            launchedAt now: Date,
            environment: [String: String] = ProcessInfo.processInfo.environment
        ) -> Date {
            if let delay = environment["CURFEW_ACCEPTANCE_LOCK_DELAY"].flatMap(TimeInterval.init) {
                return now.addingTimeInterval(delay)
            }
            return Bundle.main.object(forInfoDictionaryKey: "CurfewAcceptanceDeadline") as? Date
                ?? now.addingTimeInterval(5)
        }

        /// Where the demo keeps the lock in force. Each launch gets its own
        /// file unless `CURFEW_ACCEPTANCE_LOCK_RECORD` names one to share.
        static func recordURL(
            environment: [String: String] = ProcessInfo.processInfo.environment
        ) -> URL {
            if let path = environment["CURFEW_ACCEPTANCE_LOCK_RECORD"], !path.isEmpty {
                return URL(fileURLWithPath: path)
            }
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("CurfewDemo-\(UUID().uuidString).json")
        }
    }
#endif
