import Foundation

/// What a socket message says changed. It only chooses which read runs first;
/// the read itself decides what is true.
public struct AccountSyncHint: Equatable, Sendable {
    /// The encrypted-record namespace that changed, when the message names one.
    public let namespace: String?

    public init(message: String) {
        self.namespace = (try? JSONDecoder().decode(HintMessage.self, from: Data(message.utf8)))?
            .event?.namespace
    }
}

private struct HintMessage: Decodable {
    struct Event: Decodable {
        let namespace: String?
    }

    let event: Event?
}
