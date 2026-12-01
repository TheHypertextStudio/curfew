import AVFoundation
import CurfewKit
import Foundation

/// A source of "is a person in front of this Mac right now".
///
/// Behind a protocol for the usual testability reason and one unusual one: a
/// test that accidentally instantiated the real sensor would open the user's
/// camera. Every consumer in the app depends on this protocol, the production
/// conformance is constructed in exactly one place
/// (`CurfewAppModel+Presence.swift`), and the tests inject a fake — so there
/// is no path by which a unit run turns the light on.
///
/// Implementations must guarantee that ``stop()`` fully releases the capture
/// device. "Paused but still bound" is not an acceptable stopped state; the
/// camera indicator light going out is part of the contract.
@MainActor
protocol PersonPresenceSensing: AnyObject {
    /// Whether the user has granted camera access. Read-only — granting is
    /// the user's act, via ``requestAuthorization(completion:)``.
    var authorization: CameraAuthorization { get }

    /// Whether a capture session is currently running. `true` means the camera
    /// is on and the in-app indicator must say so.
    var isRunning: Bool { get }

    /// The most recent verdict and when it was taken.
    /// ``PersonObservation/never`` before the first analysed frame.
    var latestObservation: PersonObservation { get }

    /// Begins capture. Must be a no-op unless ``authorization`` permits it.
    func start()

    /// Ends capture and releases the camera. Must be safe to call when
    /// already stopped, and must reset ``latestObservation`` so a stale
    /// verdict cannot outlive the session that produced it.
    func stop()

    /// Asks macOS for camera access, then reports the resulting status on the
    /// main actor. Reports the current status unchanged when it is already
    /// decided, since macOS will not re-prompt.
    ///
    /// The completion is `@MainActor` because AVFoundation delivers its own
    /// callback on a private queue and every consumer of this result touches
    /// published model state; hopping once here beats every call site
    /// remembering to.
    func requestAuthorization(completion: @escaping @MainActor (CameraAuthorization) -> Void)
}

/// Production ``PersonPresenceSensing``.
///
/// A thin main-actor facade over ``CameraPresenceEngine``, which does all the
/// AVFoundation and Vision work off the main thread. The split exists because
/// `AVCaptureSession.startRunning()` blocks for up to a second and the tick
/// loop must never wait on it.
///
/// This layer owns the two refusals that keep the camera off when it should
/// be: an unauthorized start is dropped, and a start inside a unit-test host
/// is dropped. The engine below has no idea about either — it turns the camera
/// on when told, so the telling is gated here.
@MainActor
final class VisionCameraPresenceSensor: PersonPresenceSensing {
    private let engine = CameraPresenceEngine()

    /// Reads the live TCC status for video capture.
    var authorization: CameraAuthorization {
        Self.currentAuthorization
    }

    /// The process-wide camera authorization, readable without constructing a
    /// sensor. Reading TCC status neither prompts nor opens the device, so
    /// this is safe from any surface — including a Settings panel rendered
    /// before the model has ever ticked.
    static var currentAuthorization: CameraAuthorization {
        map(AVCaptureDevice.authorizationStatus(for: .video))
    }

    /// Whether the capture session is live.
    var isRunning: Bool {
        engine.isRunning
    }

    /// The most recent verdict, or ``PersonObservation/never``.
    var latestObservation: PersonObservation {
        engine.latestObservation
    }

    /// Opens the camera, unless it is unauthorized or this is a unit-test host.
    ///
    /// The test-host guard mirrors the ones on Accessibility and Notifications
    /// in ``RuntimeEnvironment``: `xcodebuild test` re-signs the app on every
    /// run, so a capture attempt would re-prompt the developer for camera
    /// access each time — and would turn their camera on to do it.
    func start() {
        guard !RuntimeEnvironment.isUnitTestHost else { return }
        guard authorization.permitsCapture else { return }
        engine.start()
    }

    /// Closes the camera and forgets the last verdict.
    func stop() {
        engine.stop()
    }

    /// Prompts for camera access when the status is undecided, then reports
    /// the outcome on the main actor.
    func requestAuthorization(
        completion: @escaping @MainActor (CameraAuthorization) -> Void
    ) {
        let current = authorization
        guard !RuntimeEnvironment.isUnitTestHost, current.canPrompt else {
            Task { @MainActor in completion(current) }
            return
        }
        AVCaptureDevice.requestAccess(for: .video) { _ in
            Task { @MainActor in
                completion(VisionCameraPresenceSensor.currentAuthorization)
            }
        }
    }

    /// Translates `AVAuthorizationStatus` into the domain enum. `@unknown`
    /// futures resolve to ``CameraAuthorization/denied`` — the safe direction,
    /// because an unrecognised status must never be read as consent.
    static func map(_ status: AVAuthorizationStatus) -> CameraAuthorization {
        switch status {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        case .authorized: .authorized
        @unknown default: .denied
        }
    }
}
