import AppKit
import CurfewKit
import SwiftUI

/// Create or change one profile: its name, whether it is the fallback, its apps and its sites.
struct WorkBlockProfileEditor: View {
    @State private var profile: WorkBlockProfile
    @State private var sitesText: String
    @State private var siteError: String?
    let save: (WorkBlockProfile) -> Void
    let cancel: () -> Void

    init(
        profile: WorkBlockProfile,
        save: @escaping (WorkBlockProfile) -> Void,
        cancel: @escaping () -> Void
    ) {
        _profile = State(initialValue: profile)
        _sitesText = State(
            initialValue: profile.allowList.webScopes
                .map { $0.origin + ($0.path ?? "") }
                .sorted()
                .joined(separator: "\n")
        )
        self.save = save
        self.cancel = cancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(profile.name.isEmpty ? "New profile" : profile.name)
                .font(CurfewTypography.title(18))
            TextField("Name, such as Snorkel", text: $profile.name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Profile name")
            Toggle("Use when no other profile matches", isOn: $profile.isDefault)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Apps").font(CurfewTypography.bodyEmphasis(12))
                    Spacer()
                    Button("Add apps…", action: addApps)
                }
                ForEach(profile.allowList.applicationBundleIDs.sorted(), id: \.self) { id in
                    HStack {
                        Text(Self.displayName(for: id))
                        Spacer()
                        Button {
                            profile.allowList.applicationBundleIDs.remove(id)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(Self.displayName(for: id))")
                    }
                    .font(CurfewTypography.body(13))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Sites, one per line").font(CurfewTypography.bodyEmphasis(12))
                TextEditor(text: $sitesText)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 90)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(CurfewTheme.surfaceMuted, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Sites, one per line")
                if let siteError {
                    Text(siteError)
                        .font(CurfewTypography.body(12))
                        .foregroundStyle(CurfewTheme.warning)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save", action: commit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 440)
    }

    private func addApps() {
        let current = profile.allowList.applicationBundleIDs.compactMap {
            try? CommitmentTimeGoal.Application(
                bundleIdentifier: $0,
                name: Self.displayName(for: $0)
            )
        }
        guard let choice = CommitmentApplicationPicker.choose(adding: current) else { return }
        profile.allowList.applicationBundleIDs = Set(choice.applications.map(\.id))
    }

    private func commit() {
        var scopes: Set<BrowserDestinationScope> = []
        for line in sitesText.split(whereSeparator: \.isNewline) {
            let raw = line.trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty else { continue }
            let value = raw.contains("://") ? raw : "https://" + raw
            guard let destination = try? NormalizedHTTPDestination(value),
                  let scope = destination.path == "/"
                  ? try? BrowserDestinationScope.validatedOrigin(destination.origin)
                  : try? BrowserDestinationScope.validatedPathPrefix(
                      origin: destination.origin, path: destination.path
                  )
            else {
                siteError = "\u{201C}\(raw)\u{201D} isn't a web address Curfew can allow."
                return
            }
            scopes.insert(scope)
        }
        profile.name = profile.name.trimmingCharacters(in: .whitespaces)
        profile.allowList.webScopes = scopes
        save(profile)
    }

    static func displayName(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return bundleID }
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }
}
