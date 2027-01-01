import SwiftUI

/// The menu commands that open Curfew and move between its sections.
struct MainWorkspaceCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openSettings) private var openSettings
    @FocusedBinding(\.workspaceSection) private var focusedSection
    let delegate: AppDelegate
    let model: CurfewAppModel

    var body: some Commands {
        delegate.openMainWindow = { openWindow(id: MainWorkspaceSection.windowID) }
        // The app's commands exist from launch even when no window ever opens,
        // so they, not a window, hand the router SwiftUI's scene actions. The
        // AppKit menu bar menu routes through it.
        model.appRouter.registerWindowActions(
            open: { openWindow(id: $0) }, dismiss: { dismissWindow(id: $0) }
        )
        model.appRouter.registerSettingsOpener { openSettings() }
        return Group {
            CommandGroup(after: .windowArrangement) {
                Button("Open Curfew") { openWindow(id: MainWorkspaceSection.windowID) }
            }
            CommandGroup(before: .sidebar) {
                ForEach(MainWorkspaceSection.allCases) { section in
                    Button(section.title) { show(section) }
                        .keyboardShortcut(section.shortcut, modifiers: .command)
                }
                Button("Customize…") {
                    model.openCustomizationStudio(scene: .today)
                    openWindow(id: MainWorkspaceSection.windowID)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                Divider()
            }
        }
    }

    /// Selects `section` in the open window, or opens the window on it.
    private func show(_ section: MainWorkspaceSection) {
        if focusedSection != nil {
            focusedSection = section
        } else {
            model.requestedWorkspaceSection = section
            openWindow(id: MainWorkspaceSection.windowID)
        }
    }
}
