import AppKit
import SwiftUI

/// Hands the hosting window to the account sign-in so its browser sheet has
/// an anchor.
struct GettingStartedWindowReader: NSViewRepresentable {
    let resolve: @MainActor (NSWindow?) -> Void

    func makeNSView(context _: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context _: Context) {
        let resolve = resolve
        DispatchQueue.main.async { resolve(view.window) }
    }
}

/// Opens the setup window at ``GettingStartedLayout/windowSize`` when no
/// earlier frame is saved. SwiftUI sizes a hidden-title-bar GeometryReader
/// window down to its minimum frame on first launch, ignoring `defaultSize`.
struct GettingStartedDefaultWindowSize: NSViewRepresentable {
    let size: CGSize

    func makeNSView(context _: Context) -> SizingView {
        SizingView(targetSize: size)
    }

    func updateNSView(_: SizingView, context _: Context) {}

    final class SizingView: NSView {
        let targetSize: CGSize
        private var applied = false

        init(targetSize: CGSize) {
            self.targetSize = targetSize
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !applied, let window else { return }
            applied = true
            let key = "NSWindow Frame \(CurfewAppModel.gettingStartedWindowID)"
            let hasSavedFrame = UserDefaults.standard.string(forKey: key) != nil
            DispatchQueue.main.async {
                guard !hasSavedFrame else { return }
                let oldFrame = window.frame
                window.setContentSize(self.targetSize)
                let newFrame = window.frame
                let origin = NSPoint(
                    x: (oldFrame.midX - newFrame.width / 2).rounded(),
                    y: (oldFrame.midY - newFrame.height / 2).rounded()
                )
                window.setFrameOrigin(origin)
            }
        }
    }
}
