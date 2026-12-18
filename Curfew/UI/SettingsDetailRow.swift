import SwiftUI

/// A row that opens more settings in a sheet, the way System Settings opens a
/// detail page from a row with a trailing chevron. Settings panes use it in
/// place of inline disclosure, so every group keeps one row height and one
/// inset.
struct SettingsDetailRow<Content: View>: View {
    let title: String
    var detail: String?
    var tone: SettingsDetailTone = .secondary
    var value: String?
    var identifier: String?
    let content: () -> Content
    @State private var isPresented = false

    init(
        title: String, detail: String? = nil, tone: SettingsDetailTone = .secondary,
        value: String? = nil, identifier: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.detail = detail
        self.tone = tone
        self.value = value
        self.identifier = identifier
        self.content = content
    }

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(alignment: .center, spacing: 8) {
                SettingsRowLabel(title: title, detail: detail, tone: tone)
                if let value {
                    Text(value)
                        .font(CurfewTypography.body(13))
                        .foregroundStyle(CurfewTheme.mutedInk)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier ?? title)
        .accessibilityHint(Text("Opens \(title)"))
        .sheet(isPresented: $isPresented) {
            SettingsDetailSheet(title: title, content: content)
        }
    }
}

/// The page a ``SettingsDetailRow`` opens: a title, a grouped form, and Done.
struct SettingsDetailSheet<Content: View>: View {
    let title: String
    let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(CurfewTypography.title(18))
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, CurfewSpacing.xLarge)
                .padding(.top, CurfewSpacing.large)
            Form {
                content()
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("settings-detail-done")
            }
            .padding(CurfewSpacing.medium)
        }
        .frame(width: 560, height: 600)
        .background(CurfewTheme.canvas)
    }
}
