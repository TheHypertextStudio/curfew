import Foundation

enum CommitmentTimeZoneDisplay {
    static func identifiers(current: String) -> [String] {
        Array(Set(TimeZone.knownTimeZoneIdentifiers + [current])).sorted()
    }

    static func title(_ identifier: String) -> String {
        let display = TimeZone(identifier: identifier)?.localizedName(
            for: .generic,
            locale: .current
        )
        return display.map { "\($0) — \(identifier)" } ?? identifier
    }
}
