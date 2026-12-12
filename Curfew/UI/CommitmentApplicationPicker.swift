import AppKit
import CurfewKit
import UniformTypeIdentifiers

/// Asks the person for apps to restrict during a commitment. Curfew itself and
/// the apps macOS needs to stay usable are refused rather than added.
enum CommitmentApplicationPicker {
    struct Choice {
        let applications: [CommitmentTimeGoal.Application]
        let rejectedSome: Bool
    }

    /// Returns nil when the person cancels. Apps already in `current` are kept
    /// once, compared without case.
    @MainActor
    static func choose(adding current: [CommitmentTimeGoal.Application]) -> Choice? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK else { return nil }
        var applications = current
        var rejected = false
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  !CommitmentProtectedApplications.contains(
                      id, ownBundleIdentifier: Bundle.main.bundleIdentifier
                  ),
                  let app = try? CommitmentTimeGoal.Application(
                      bundleIdentifier: id,
                      name: FileManager.default.displayName(atPath: url.path)
                  ) else {
                rejected = true
                continue
            }
            if !applications.contains(where: { $0.id.lowercased() == app.id.lowercased() }) {
                applications.append(app)
            }
        }
        return Choice(applications: applications, rejectedSome: rejected)
    }
}
