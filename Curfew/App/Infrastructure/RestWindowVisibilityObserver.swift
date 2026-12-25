import AppKit

/// Native visibility can arrive after ordering a window, without another tick,
/// and macOS can hand the keyboard to a covering window by itself, as it does
/// after a Space switch.
@MainActor
final class RestWindowVisibilityObserver: NSObject, NSWindowDelegate {
    private let reconcile: () -> Void
    private let becameKey: (NSWindow) -> Void
    private let resignedKey: () -> Void

    init(
        reconcile: @escaping () -> Void, becameKey: @escaping (NSWindow) -> Void = { _ in },
        resignedKey: @escaping () -> Void = {}
    ) {
        self.reconcile = reconcile
        self.becameKey = becameKey
        self.resignedKey = resignedKey
    }

    func windowDidResignKey(_: Notification) {
        resignedKey()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            becameKey(window)
        }
    }

    func windowDidChangeOcclusionState(_: Notification) {
        reconcile()
    }
}
