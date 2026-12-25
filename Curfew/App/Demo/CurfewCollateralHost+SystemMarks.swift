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
    }
#endif
