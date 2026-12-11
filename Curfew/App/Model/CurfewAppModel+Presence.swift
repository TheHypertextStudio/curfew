import AppKit
import CurfewKit
import Foundation

/// Presence detection wiring for `CurfewAppModel`.
///
/// Three responsibilities, in tick order:
///
/// 1. ``samplePresence()`` — reconcile the camera against the user's consent,
///    fuse HID idleness with the camera signal, publish the result.
/// 2. ``evaluateDistractionWarning()`` — decide whether a present-but-idle
///    user gets a nudge, and deliver it.
/// 3. The audit emitters — record every transition, and never a frame.
///
/// The privacy-relevant invariant lives in ``samplePresence()``: the only
/// argument that can put the camera into a running state is
/// `settings.presence.cameraEnabled`, and nothing else in the app calls
/// `PersonPresenceSensing.start()`.
@MainActor
extension CurfewAppModel {
    /// The presence monitor for this model, created and wired on first access.
    ///
    /// Constructing the production sensor does **not** open the camera —
    /// `VisionCameraPresenceSensor.start()` is the only thing that does, and
    /// `PresenceMonitor` calls it only behind the consent gate.
    var presenceMonitor: PresenceMonitor {
        if let monitor = runtimeState.presenceMonitor {
            return monitor
        }
        let fallback: any PersonPresenceSensing
        #if DEBUG
            fallback = isDemoSession ? DemoPresenceSensor() : VisionCameraPresenceSensor()
        #else
            fallback = VisionCameraPresenceSensor()
        #endif
        let sensor = runtimeState.presenceSensorOverride ?? fallback
        let monitor = PresenceMonitor(
            idleWatcher: idleWatcher,
            sensor: sensor,
            now: currentTime
        )
        runtimeState.presenceMonitor = monitor
        wirePresenceCallbacks(monitor)
        return monitor
    }

    /// Test seam. Assigning a sensor here builds this model's monitor around
    /// it, so a suite can drive presence without a camera.
    var presenceSensorOverride: (any PersonPresenceSensing)? {
        get { runtimeState.presenceSensorOverride }
        set { runtimeState.presenceSensorOverride = newValue }
    }

    // MARK: - Published-equivalent reads

    // These deliberately read `runtimeState` instead of touching
    // `presenceMonitor`, so rendering a view never constructs a sensor. A
    // model that has not ticked reports the honest default: nothing known,
    // camera off.

    /// The fused presence verdict. ``PresenceState/unknown`` before the first
    /// sample, which is also the steady state on a default install.
    var presenceState: PresenceState {
        _ = presenceRevision
        return runtimeState.presenceMonitor?.state ?? .unknown
    }

    /// The camera's contribution to the current verdict, after the staleness
    /// check. ``PersonSignal/unavailable`` whenever the camera is off — which
    /// is what a default install reports forever.
    var presenceSignal: PersonSignal {
        _ = presenceRevision
        return runtimeState.presenceMonitor?.personSignal ?? .unavailable
    }

    /// Whether the camera is on right now. Drives the in-app indicator, which
    /// must never claim the camera is off while a session is live.
    var isPresenceCameraLive: Bool {
        _ = presenceRevision
        return runtimeState.presenceMonitor?.isCameraLive ?? false
    }

    /// Whether Curfew wants the camera on but does not have it — access
    /// granted and the setting on, yet no session. Surfaced in Settings so a
    /// broken camera does not look like working presence detection.
    var isPresenceCameraStalled: Bool {
        _ = presenceRevision
        guard let monitor = runtimeState.presenceMonitor else {
            return false
        }
        return monitor.wantsCamera && !monitor.isCameraLive
    }

    /// Live camera authorization, read straight from the sensor so a change
    /// made in System Settings shows without a relaunch. Falls back to the
    /// process-wide status when no monitor exists yet.
    var presenceCameraAuthorization: CameraAuthorization {
        _ = presenceRevision
        guard let monitor = runtimeState.presenceMonitor else {
            return isDemoSession ? .notDetermined : VisionCameraPresenceSensor.currentAuthorization
        }
        return monitor.authorization
    }

    // MARK: - Tick

    /// One presence cycle. Called from `tick()` immediately after
    /// `idleWatcher.sample()` so both halves of the fusion describe the same
    /// instant.
    ///
    /// The camera gate is this one call: `cameraEnabled` comes from the user's
    /// persisted setting, which defaults to `false` and which only the
    /// Settings window can change. Turning the setting off here takes the
    /// camera down on the next tick — within a second — rather than at the
    /// next launch.
    func samplePresence() {
        presenceMonitor.sample(
            now: currentTime,
            cameraEnabled: settings.presence.cameraEnabled
        )
    }

    /// Decides whether to nudge a present-but-idle user, and does it.
    ///
    /// Delivery is a notification rather than an overlay on purpose: the state
    /// this fires in is one where the user is *at* the machine but not using
    /// it, and something that seizes the screen would interrupt the reading or
    /// the call that Curfew cannot distinguish from drift.
    func evaluateDistractionWarning() {
        guard let monitor = runtimeState.presenceMonitor else { return }
        let presence = settings.presence
        let verdict = presence.distractionPolicy.decide(
            state: monitor.state,
            phase: state.phase,
            timeline: .init(
                stateEnteredAt: monitor.stateEnteredAt,
                lastWarnedAt: runtimeState.lastPresenceWarningAt,
                now: currentTime
            ),
            // Both switches, folded here rather than inside the policy: the
            // camera being off means the fused state is `.unknown` anyway, but
            // stating the dependency at the call site keeps "no camera, no
            // nudge" true by construction rather than by consequence.
            isEnabled: presence.cameraEnabled && presence.warnsWhenDistracted
        )
        guard verdict.isWarn else { return }

        let sustained = monitor.secondsInState(at: currentTime)
        runtimeState.lastPresenceWarningAt = currentTime
        notificationManager.voice = voice
        notificationManager.deliverDistractionNudge()
        recordAuditDistractionWarning(sustainedSeconds: sustained)
    }

    /// Stops the camera on quit and records the closing bracket.
    func shutDownPresence() {
        runtimeState.presenceMonitor?.shutDown()
    }

    /// Prompts for camera access, then persists the user's choice to turn
    /// presence detection on only if it was actually granted.
    ///
    /// The order matters. Flipping the setting first and prompting second
    /// would leave a persisted `cameraEnabled: true` on a machine where access
    /// was refused — a stored intent to run a camera the user just declined.
    func enablePresenceDetection() {
        presenceMonitor.requestCameraAuthorization { [weak self] status in
            guard let self else { return }
            invalidatePresence()
            guard status.permitsCapture else { return }
            settings.presence.cameraEnabled = true
        }
    }

    /// Opens the Camera pane of System Settings.
    ///
    /// The only remediation available once access has been denied: macOS will
    /// not re-prompt, so Curfew has to hand the user to the switch rather than
    /// ask again. Guarded against the unit-test host so a suite never opens
    /// System Settings on the developer's desktop.
    func openCameraPrivacySettings() {
        guard !isDemoSession, !RuntimeEnvironment.isUnitTestHost, let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Turns presence detection off and takes the camera down immediately.
    ///
    /// Does not wait for the next tick: the user asked for the camera to stop,
    /// and a second of green light after that request is a second too long.
    func disablePresenceDetection() {
        settings.presence.cameraEnabled = false
        presenceMonitor.sample(now: currentTime, cameraEnabled: false)
    }

    // MARK: - Wiring

    private func invalidatePresence() {
        presenceRevision &+= 1
    }

    private func wirePresenceCallbacks(_ monitor: PresenceMonitor) {
        monitor.onStateChanged = { [weak self] _, _ in
            // Computed reads track the revision without constructing a sensor.
            self?.invalidatePresence()
            // Tell the coordinator this Mac is live as of a moment that just
            // mattered. The verdict itself does not travel —
            // `DeviceStatusPublication`
            // has no presence field — so what crosses the wire is the refreshed
            // `observedAt` and the enforcement scalars beside it.
            self?.publishDeviceStatus(trigger: .presence)
        }
        monitor.onCameraStarted = { [weak self] in
            self?.invalidatePresence()
            self?.recordAuditCameraStarted()
        }
        monitor.onCameraStopped = { [weak self] reason in
            self?.invalidatePresence()
            self?.recordAuditCameraStopped(reason)
        }
        monitor.onAuthorizationChanged = { [weak self] previous, current in
            self?.invalidatePresence()
            self?.recordAuditCameraAuthorization(from: previous, to: current)
        }
    }
}
