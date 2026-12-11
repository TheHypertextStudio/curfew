import AppKit
import CurfewKit
import SwiftUI

/// Owns the ordinary window that holds Sunrise and an evening close-out
/// carried past unlock. The window sits at the normal level, activates like
/// any app window and closes with its close button. Closing it by hand skips
/// the reflection it was showing, so it does not come back the same day.
@MainActor
final class ReflectionWindowController: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    private(set) var content: OverlayPlan.ReflectionWindow?
    private weak var model: CurfewAppModel?
    private var isClosingForModel = false
    private let present: (NSWindow) -> Void

    init(present: @escaping (NSWindow) -> Void = ReflectionWindowController.bringForward) {
        self.present = present
    }

    static func bringForward(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Shows `content`, or closes the window when there is nothing to reflect on.
    func sync(_ content: OverlayPlan.ReflectionWindow?, model: CurfewAppModel) {
        self.model = model
        guard let content else {
            close()
            return
        }
        self.content = content
        if let window {
            if window.title != Self.title(for: content) {
                window.title = Self.title(for: content)
            }
            return
        }
        let window = makeWindow(model: model, content: content)
        self.window = window
        present(window)
    }

    func close() {
        content = nil
        guard let window else { return }
        isClosingForModel = true
        window.close()
        isClosingForModel = false
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing === window else { return }
        window = nil
        closing.delegate = nil
        closing.contentView = nil
        guard !isClosingForModel, let content, let model else {
            content = nil
            return
        }
        self.content = nil
        switch content {
        case .morning: model.skipReflection(gate: .morning)
        case .evening: model.skipReflection(gate: .evening)
        }
    }

    private static func title(for content: OverlayPlan.ReflectionWindow) -> String {
        switch content {
        case .morning: "Good morning"
        case .evening: "Close out the day"
        }
    }

    private func makeWindow(
        model: CurfewAppModel, content: OverlayPlan.ReflectionWindow
    ) -> NSWindow {
        let configuration = OverlayCoordinator.reflectionWindowConfiguration
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let size = NSSize(
            width: min(1080, visible.width * 0.9), height: min(760, visible.height * 0.9)
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: configuration.styleMask,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.level = configuration.level
        window.collectionBehavior = configuration.collectionBehavior
        window.isMovable = configuration.isMovable
        window.hidesOnDeactivate = configuration.hidesOnDeactivate
        window.canHide = configuration.canHide
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = Self.title(for: content)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.minSize = NSSize(width: 640, height: 560)
        window.setAccessibilityIdentifier("reflection-window")
        window.delegate = self
        let host = NSHostingView(rootView: ReflectionWindowView().environment(model)
            .curfewTheme(model))
        host.setAccessibilityIdentifier("reflection-content")
        window.contentView = host
        window.center()
        return window
    }
}
