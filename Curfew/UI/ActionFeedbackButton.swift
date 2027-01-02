import AppKit
import Observation
import SwiftUI

/// The state behind ``ActionFeedbackButton``. A button whose action leaves no
/// other mark on screen shows that it worked, then returns to its label.
@MainActor
@Observable
final class ActionFeedback {
    enum Phase: Equatable {
        case idle, working, done, failed
    }

    static let resetDelay: Duration = .seconds(3)
    static let failedTitle = "Try again"

    private(set) var phase: Phase = .idle
    let doneTitle: String
    @ObservationIgnored private let wait: @MainActor () async -> Void
    @ObservationIgnored private let announce: @MainActor (String) -> Void
    @ObservationIgnored private var generation = 0

    init(
        doneTitle: String,
        wait: @escaping @MainActor () async
            -> Void = { try? await Task.sleep(for: ActionFeedback.resetDelay) },
        announce: @escaping @MainActor (String) -> Void = ActionFeedback.announceToVoiceOver
    ) {
        self.doneTitle = doneTitle
        self.wait = wait
        self.announce = announce
    }

    func run(_ action: @MainActor () async throws -> Void) async {
        generation += 1
        let mine = generation
        phase = .working
        do {
            try await action()
            phase = .done
            announce(doneTitle)
        } catch {
            phase = .failed
            announce("Failed. \(Self.failedTitle).")
        }
        await wait()
        // A later press owns the label now; this one's reset would cut its
        // done state short.
        if generation == mine {
            phase = .idle
        }
    }

    static func announceToVoiceOver(_ text: String) {
        NSAccessibility.post(
            element: NSApp.mainWindow ?? NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }
}

/// A button for an action with no other visible result, such as copying.
/// After a press it shows a check and the past-tense label for three seconds,
/// or "Try again" if the action threw. Every label is laid out at once, so the
/// button keeps the width of its longest label and the row never shifts.
struct ActionFeedbackButton<Style: ButtonStyle>: View {
    let title: String
    let action: @MainActor () async throws -> Void
    let style: Style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var feedback: ActionFeedback

    init(
        _ title: String,
        doneTitle: String,
        style: Style,
        action: @escaping @MainActor () async throws -> Void
    ) {
        self.title = title
        self.action = action
        self.style = style
        _feedback = State(initialValue: ActionFeedback(doneTitle: doneTitle))
    }

    /// Shares the state with the caller, so a test can drive the button.
    init(
        _ title: String,
        feedback: ActionFeedback,
        style: Style,
        action: @escaping @MainActor () async throws -> Void
    ) {
        self.title = title
        self.action = action
        self.style = style
        _feedback = State(initialValue: feedback)
    }

    var body: some View {
        Button {
            Task { await feedback.run(action) }
        } label: {
            ZStack {
                label(for: .idle).hidden()
                label(for: .done).hidden()
                label(for: .failed).hidden()
                label(for: feedback.phase == .working ? .idle : feedback.phase)
            }
        }
        .buttonStyle(style)
        .accessibilityLabel(currentTitle)
        .disabled(feedback.phase == .working)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: feedback.phase
        )
    }

    private var currentTitle: String {
        switch feedback.phase {
        case .idle, .working: title
        case .done: feedback.doneTitle
        case .failed: ActionFeedback.failedTitle
        }
    }

    @ViewBuilder
    private func label(for phase: ActionFeedback.Phase) -> some View {
        switch phase {
        case .idle, .working:
            Text(title)
        case .done:
            Label(feedback.doneTitle, systemImage: "checkmark")
        case .failed:
            Label(ActionFeedback.failedTitle, systemImage: "exclamationmark.arrow.circlepath")
        }
    }
}
