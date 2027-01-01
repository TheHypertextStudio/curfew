import Foundation
import SwiftUI

/// Centralized, debounced VoiceOver announcer for Curfew's lifecycle
/// transitions. Uses an injectable sink so unit tests can verify every spoken
/// state change without running VoiceOver.
@MainActor
final class CurfewAccessibilityAnnouncer {
    static let shared = CurfewAccessibilityAnnouncer()

    private let sink: (String) -> Void
    private var lastMessage: String?
    private var lastTime: Date = .distantPast
    private let minimumInterval: TimeInterval

    init(
        minimumInterval: TimeInterval = 0.35,
        sink: @escaping (String) -> Void = { message in
            AccessibilityNotification.Announcement(message).post()
        }
    ) {
        self.minimumInterval = minimumInterval
        self.sink = sink
    }

    /// Announces `message` if it is non-empty and not an immediate duplicate.
    func announce(_ message: String, now: Date = Date()) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if trimmed == lastMessage, now.timeIntervalSince(lastTime) < minimumInterval {
            return
        }
        lastMessage = trimmed
        lastTime = now
        sink(trimmed)
    }

    func reset() {
        lastMessage = nil
        lastTime = .distantPast
    }
}
