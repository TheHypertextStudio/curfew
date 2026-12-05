import CurfewKit
import Darwin
import Foundation

/// Where ``WallClockWatch`` reads the boot and the time since boot.
struct WallClockSource {
    var bootSession: () -> String?
    var elapsedSeconds: () -> TimeInterval

    static let system = WallClockSource(
        bootSession: {
            var size = 0
            guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else {
                return nil
            }
            var buffer = [CChar](repeating: 0, count: size)
            guard sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 else {
                return nil
            }
            return String(cString: buffer)
        },
        // CLOCK_MONOTONIC_RAW counts through sleep and ignores clock changes.
        elapsedSeconds: { TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }
    )
}

/// Notices when someone moves the system clock.
///
/// It keeps the latest reading in memory and saves one at most hourly, so a
/// relaunch in the same boot still compares against a recent reading. A clock
/// moved while Curfew is not running and then rebooted goes unnoticed, since
/// time since boot restarts.
final class WallClockWatch {
    static let defaultsKey = "curfew.wallClockReading.v1"
    private static let saveInterval: TimeInterval = 3600

    private let source: WallClockSource
    private let defaults: UserDefaults
    private lazy var bootSession = source.bootSession()
    private var last: WallClockReading?
    private var lastSavedElapsed: TimeInterval?

    init(source: WallClockSource, defaults: UserDefaults) {
        self.source = source
        self.defaults = defaults
        self.last = defaults.data(forKey: Self.defaultsKey).flatMap {
            try? JSONDecoder().decode(WallClockReading.self, from: $0)
        }
    }

    /// How far the clock moved beyond elapsed time since the previous call,
    /// or `nil` when it did not move.
    func offset(at wallTime: Date) -> TimeInterval? {
        guard let bootSession else { return nil }
        let reading = WallClockReading(
            bootSession: bootSession, wallTime: wallTime, elapsedSeconds: source.elapsedSeconds()
        )
        let offset = last.flatMap { reading.wallClockOffset(since: $0) }
        last = reading
        if offset != nil || lastSavedElapsed.map({
            reading.elapsedSeconds - $0 >= Self.saveInterval
        }) ?? true {
            save(reading)
        }
        return offset
    }

    private func save(_ reading: WallClockReading) {
        guard let data = try? JSONEncoder().encode(reading) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
        lastSavedElapsed = reading.elapsedSeconds
    }
}
