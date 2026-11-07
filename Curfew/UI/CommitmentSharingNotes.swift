import SwiftUI

struct CommitmentSharingNotes: View {
    let message: String?
    let prepared: Bool
    let unavailable: Bool

    var body: some View {
        if let message {
            Text(message).foregroundStyle(CurfewTheme.mutedInk)
        }
        if prepared {
            Text("Changes are unavailable until this window ends.")
                .foregroundStyle(CurfewTheme.mutedInk)
        }
        if unavailable {
            Text("Curfew can’t check sharing status. Reconnect your account and try again.")
                .foregroundStyle(CurfewTheme.warning)
        }
    }
}
