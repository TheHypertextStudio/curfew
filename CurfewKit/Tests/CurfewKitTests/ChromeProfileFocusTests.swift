@testable import CurfewKit
import Foundation
import Testing

@Suite("Chrome profile focus")
struct ChromeProfileFocusTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ seconds: Double) -> Date {
        origin.addingTimeInterval(seconds)
    }

    private func report(_ key: String, focused: Bool, at seconds: Double) -> BrowserProfileFocus {
        BrowserProfileFocus(
            profileKey: key,
            focused: focused,
            reportedAt: at(seconds),
            seenAt: at(seconds)
        )
    }

    @Test("A profile with the extension that reports focus is the front profile")
    func extensionProfileInFront() {
        let state = ChromeProfileCheck.state(
            reports: [report("work", focused: true, at: 10)], chromeFrontSince: at(9), now: at(11)
        )
        #expect(state == .extensionProfile)
    }

    @Test("Chrome in front with no profile claiming focus is a profile without the extension")
    func unknownProfileInFront() {
        let state = ChromeProfileCheck.state(
            reports: [report("work", focused: false, at: 10)], chromeFrontSince: at(9), now: at(13)
        )
        #expect(state == .profileWithoutExtension)
    }

    @Test("No extension in any profile means every Chrome window is unprotected")
    func noExtensionAnywhere() {
        #expect(ChromeProfileCheck.state(reports: [], chromeFrontSince: at(0), now: at(5))
            == .profileWithoutExtension)
    }

    @Test("Right after Chrome comes forward the check waits for the extension to report")
    func gracePeriod() {
        let state = ChromeProfileCheck.state(
            reports: [report("work", focused: false, at: 1)], chromeFrontSince: at(10),
            now: at(10.5)
        )
        #expect(state == .pending)
    }

    @Test("A focus claim from a profile that stopped reporting is not trusted")
    func staleClaim() {
        let state = ChromeProfileCheck.state(
            reports: [report("work", focused: true, at: 0)], chromeFrontSince: at(1), now: at(200)
        )
        #expect(state == .profileWithoutExtension)
    }

    @Test("A blur in one profile does not revoke another profile's focus")
    func blurDoesNotRevokeOtherProfiles() {
        let state = ChromeProfileCheck.state(
            reports: [
                report("work", focused: true, at: 10),
                report("school", focused: false, at: 12)
            ],
            chromeFrontSince: at(5), now: at(15)
        )
        #expect(state == .extensionProfile)
    }

    @Test("The store keeps one record per profile")
    func storeRoundTrip() throws {
        let store = BrowserNativeStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("focus-\(UUID().uuidString)", isDirectory: true)
        )
        try store.activate()
        try store.recordFocus(profileKey: "work", focused: true, at: at(1))
        try store.recordFocus(profileKey: "work", focused: false, at: at(2))
        try store.recordFocus(profileKey: "school", focused: true, at: at(3))
        let reports = try store.profileFocus()
        #expect(reports.count == 2)
        #expect(reports.first { $0.profileKey == "work" }?.focused == false)
    }
}
