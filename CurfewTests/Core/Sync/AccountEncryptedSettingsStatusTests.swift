@testable import Curfew
import CurfewKit
import Foundation
import XCTest

/// A coordinator poll proves the connection, and a settings read proves the
/// encrypted settings were fetched and accepted. Only both together, with no
/// unpublished local change, may report the account as synchronized.
@MainActor
final class AccountEncryptedSettingsStatusTests: XCTestCase {
    private let polledAt = Date(timeIntervalSince1970: 1_800_000_123)

    func testPollAloneStaysPending() {
        let (engine, transport) = startedEngine()

        transport.callbacks?.onSynchronized(polledAt)

        XCTAssertEqual(engine.syncStatus, .pendingEncryption)
    }

    func testPollAndSettingsReadMarkSynchronized() {
        let (engine, transport) = startedEngine()

        transport.callbacks?.onSynchronized(polledAt)
        transport.callbacks?.onEncryptedSettingsRead(polledAt)

        XCTAssertEqual(engine.syncStatus, .synchronized(polledAt))
    }

    func testSettingsReadBeforePollCompletesSynchronizesOnThePoll() {
        let (engine, transport) = startedEngine()

        transport.callbacks?.onEncryptedSettingsRead(polledAt)
        XCTAssertEqual(engine.syncStatus, .connecting)
        transport.callbacks?.onSynchronized(polledAt)

        XCTAssertEqual(engine.syncStatus, .synchronized(polledAt))
    }

    func testLocalPendingChangesKeepTheStatusPending() {
        let (engine, transport) = startedEngine()
        engine.noteLocalSettingsChanged()

        transport.callbacks?.onSynchronized(polledAt)
        transport.callbacks?.onEncryptedSettingsRead(polledAt)

        XCTAssertEqual(engine.syncStatus, .pendingEncryption)
    }

    func testGoingOfflineRequiresAFreshSettingsRead() {
        let (engine, transport) = startedEngine()
        transport.callbacks?.onSynchronized(polledAt)
        transport.callbacks?.onEncryptedSettingsRead(polledAt)

        transport.callbacks?.onOffline()
        transport.callbacks?.onSynchronized(polledAt.addingTimeInterval(60))

        XCTAssertEqual(engine.syncStatus, .pendingEncryption)
    }

    private func startedEngine() -> (AccountSyncEngine, SettingsReadTransport) {
        let transport = SettingsReadTransport()
        let engine = AccountSyncEngine(transport: transport)
        engine.start(enrollment: AccountDeviceEnrollment(
            deviceID: UUID(), keyEpoch: 1, enrolledAt: Date(timeIntervalSince1970: 1_800_000_000)
        ))
        return (engine, transport)
    }
}

@MainActor
private final class SettingsReadTransport: AccountSyncTransporting {
    private(set) var callbacks: AccountSyncTransportCallbacks?

    func connect(deviceID _: UUID, callbacks: AccountSyncTransportCallbacks) {
        self.callbacks = callbacks
    }

    func publishDeviceStatus(_: DeviceStatusReport, deviceID _: UUID) {}
    func disconnect() {}
}
