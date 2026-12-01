import CurfewKit
import SwiftUI

/// Camera presence consent, live status, distraction reminder settings, and
/// privacy disclosure rendered under Settings → Presence.
struct SettingsPresencePanel: View {
    @Environment(CurfewAppModel.self) private var model
    @State private var showsPresencePrivacy: Bool

    init(expandedDetails: Bool = false) {
        _showsPresencePrivacy = State(initialValue: expandedDetails)
    }

    var body: some View {
        Section {
            Text(Self.presenceExplanation)
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)

            CameraLiveIndicator(isLive: model.isPresenceCameraLive) {
                model.disablePresenceDetection()
            }
            Text(Self.presencePrivacySummary)
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            presenceConsentControl
            if model.settings.presence.cameraEnabled {
                presenceStatusLine
            }
            DisclosureGroup("Camera data and privacy", isExpanded: $showsPresencePrivacy) {
                presenceDataStatement
                    .padding(.top, 8)
            }
        }
        if model.settings.presence.cameraEnabled {
            Section {
                CurfewSectionTitle(title: "Reminders")
                presenceNudgeControls
            }
        }
    }

    @ViewBuilder
    private var presenceConsentControl: some View {
        switch model.presenceCameraAuthorization {
        case .restricted:
            Label(Self.presenceRestrictedNote, systemImage: "lock.fill")
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        case .denied:
            VStack(alignment: .leading, spacing: 8) {
                Text(Self.presenceDeniedNote)
                    .font(CurfewTypography.body(13))
                    .foregroundStyle(CurfewTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Camera Settings") {
                    model.openCameraPrivacySettings()
                }
                .buttonStyle(CurfewSecondaryButtonStyle())
            }
        case .notDetermined, .authorized:
            SettingsToggleRow(
                title: "Use the camera to detect whether I'm at my Mac",
                isOn: Binding(
                    get: { model.settings.presence.cameraEnabled },
                    set: { wantsOn in
                        if wantsOn {
                            model.enablePresenceDetection()
                        } else {
                            model.disablePresenceDetection()
                        }
                    }
                )
            )
        }
    }

    @ViewBuilder
    private var presenceStatusLine: some View {
        if model.isPresenceCameraStalled {
            Label(Self.presenceStalledNote, systemImage: "video.slash")
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.warning)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Right now: \(Self.presenceDescription(model.presenceState))")
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var presenceNudgeControls: some View {
        @Bindable var model = model
        SettingsToggleRow(
            title: "Remind me when I'm at my Mac but inactive.",
            isOn: $model.settings.presence.warnsWhenDistracted
        )

        SettingsValueRow(
            title: "Additional delay", value: presenceMinutesBinding(\.distractionSustainedSeconds),
            range: DistractionWarningPolicy.sustainedFloorSeconds / 60
                ... DistractionWarningPolicy.sustainedCeilingSeconds / 60,
            usesMinutes: true
        )
        .disabled(!model.settings.presence.warnsWhenDistracted)

        SettingsValueRow(
            title: "Repeat at most every",
            value: presenceMinutesBinding(\.distractionRepeatSeconds),
            range: DistractionWarningPolicy.repeatFloorSeconds / 60
                ... DistractionWarningPolicy.repeatCeilingSeconds / 60,
            step: 5, usesMinutes: true
        )
        .disabled(!model.settings.presence.warnsWhenDistracted)

        Text(Self.presenceNudgeNote)
            .font(CurfewTypography.body(13))
            .foregroundStyle(CurfewTheme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var presenceDataStatement: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What the camera does and doesn't do")
                .font(CurfewTypography.bodyEmphasis(12))
            ForEach(Self.presenceDataFacts, id: \.self) { fact in
                Text("• \(fact)")
                    .font(CurfewTypography.body(13))
                    .foregroundStyle(CurfewTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func presenceMinutesBinding(
        _ keyPath: WritableKeyPath<PresenceDetectionPolicy, Int>
    ) -> Binding<Int> {
        Binding(
            get: { model.settings.presence[keyPath: keyPath] / 60 },
            set: { model.settings.presence[keyPath: keyPath] = $0 * 60 }
        )
    }

    static let presenceExplanation = """
    Curfew uses the camera to estimate whether someone is at your Mac. \
    It cannot tell whether you're working.
    """

    static let presencePrivacySummary = """
    Camera frames stay on this Mac. Curfew does not save images or identify people.
    """

    static let presenceRestrictedNote = """
    Camera access is blocked by a profile on this Mac, so presence detection \
    can't run. Contact the person who manages this Mac to change the restriction.
    """

    static let presenceDeniedNote = """
    Curfew doesn't have camera access. Presence detection stays off until you \
    grant it in System Settings → Privacy & Security → Camera.
    """

    static let presenceStalledNote = """
    Presence detection is on, but the camera isn't available — another app may \
    be using it. Curfew is falling back to keyboard activity alone.
    """

    static let presenceNudgeNote = """
    Curfew detects inactivity after \(Int(IdleWatcher.defaultIdleThresholdSeconds) / 60) \
    minutes without keyboard or pointer input. The additional delay starts when \
    the camera detects a person and Curfew detects inactivity. Reminders do not \
    start a lockout. Curfew does not show them during lockout or when the camera \
    detects no person.
    """

    static let presenceDataFacts = [
        "Captured: video frames from the camera, about one every two seconds, "
            + "kept in memory only while Curfew analyses them.",
        "Derived: one yes-or-no answer — was a person visible — and the time "
            + "it was taken. No identity, no face print, no photo, no count.",
        "Retained: the yes-or-no answer, until the next one replaces it. "
            + "Frames are never written to disk and never leave this Mac.",
        "Recorded: changes in input activity and estimated presence go to "
            + "Curfew's audit log, along with every time the camera starts and "
            + "stops. The log contains no images.",
        "Switching this off ends the capture session and "
            + "releases the camera. Curfew ships with it off."
    ]

    static func presenceDescription(_ state: PresenceState) -> String {
        switch state {
        case .working:
            "recent keyboard or pointer input"
        case .presentButIdle:
            "person detected, but no recent input"
        case .absent:
            "no person detected by the camera"
        case .unknown:
            "Curfew can't determine whether you're at your Mac."
        }
    }
}
