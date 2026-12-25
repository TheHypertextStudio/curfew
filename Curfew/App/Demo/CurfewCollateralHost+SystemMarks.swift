import AppKit

#if DEBUG
    extension CurfewCollateralHost {
        /// macOS covers the buttons of a window being recorded with its purple
        /// sharing badge, and draws no badge when they are hidden.
        static func hideButtons(of window: NSWindow) {
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(kind)?.isHidden = true
            }
        }

        /// An empty answer gets a Writing Tools button in a window of its own,
        /// which a capture includes. It opens with the text field and stays, so
        /// this has to run before any window does.
        static func turnOffWritingTools() {
            guard let getter = class_getInstanceMethod(
                NSTextView.self, #selector(getter: NSTextView.writingToolsBehavior)
            ) else { return }
            let isOff: @convention(block) (AnyObject) -> Int = { _ in
                NSWritingToolsBehavior.none.rawValue
            }
            method_setImplementation(getter, imp_implementationWithBlock(isOff))
        }

        /// macOS stops animating a window nobody can see, so a recording of one
        /// freezes. SwiftUI bars its windows from another app's full-screen
        /// Space, and a click on another app can cover them.
        static func keepInView(_ window: NSWindow) {
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            // The capture tool finds only windows at the normal level, so the
            // window cannot float above the others instead.
            Task {
                let changes = NotificationCenter.default.notifications(
                    named: NSWindow.didChangeOcclusionStateNotification, object: window
                )
                for await _ in changes where !window.occlusionState.contains(.visible) {
                    window.orderFrontRegardless()
                }
            }
        }
    }
#endif
