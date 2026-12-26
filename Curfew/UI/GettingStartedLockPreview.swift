import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// What tonight's lock looks like, drawn still by the lock's own view from the
/// person's theme. It has an obvious way out and is not the real lock: no kiosk
/// mode, no key interception, no enforcement state.
struct GettingStartedLockPreviewView: View {
    let content: LockPreviewContent
    let model: CurfewAppModel
    let onEnd: () -> Void
    @State private var display = DisplayReveal()
    @State private var scene = LockScene()
    @AccessibilityFocusState private var endFocused: Bool

    private var night: RestScreenPreview {
        RestScreenPreview(
            subject: .lock, now: content.curfew, curfew: content.curfew, unlock: content.unlock
        )
    }

    var body: some View {
        RestScreenView(model: model, display: display, scene: scene, preview: night)
            .allowsHitTesting(false)
            // At the top, because the lock has its own button at the bottom.
            .overlay(alignment: .top) {
                Button(GettingStartedCopy.endPreview, action: onEnd)
                    .buttonStyle(PreviewEndButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .accessibilityFocused($endFocused)
                    .padding(.top, GettingStartedLayout.spacing40)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onEnd)
            .onAppear {
                display.isVisible = true
                scene.settle(at: content.curfew)
                endFocused = true
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Lock preview")
    }
}

/// Floating capsule over the scene.
private struct PreviewEndButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .sundownFont(.button, size: 15)
            .padding(.horizontal, GettingStartedLayout.spacing24)
            .padding(.vertical, GettingStartedLayout.spacing12)
            .foregroundStyle(GettingStartedPalette.panelText)
            .background(.white.opacity(0.2), in: .capsule)
            // Fill only: a stroked Capsule overlay drew a second straight
            // outline on the frame's left and right edges. The focus ring
            // follows the capsule.
            .contentShape(.focusEffect, Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Covers the screen setup is on with the preview, above ordinary windows
/// but below anything the system shows, and takes key focus so Escape ends it.
@MainActor
final class LockPreviewWindowPresenter: LockPreviewPresenting {
    private let model: CurfewAppModel
    private var window: NSWindow?

    init(model: CurfewAppModel) {
        self.model = model
    }

    func show(_ content: LockPreviewContent, onEnd: @escaping () -> Void) {
        hide()
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.frame else { return }
        let window = PreviewWindow(
            contentRect: frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.collectionBehavior = [.fullScreenAuxiliary, .transient]
        window.contentView = NSHostingView(rootView: GettingStartedLockPreviewView(
            content: content,
            model: model,
            onEnd: onEnd
        ))
        window.setFrame(frame, display: true)
        window.makeKeyAndOrderFront(nil)
        self.window = window
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
    }
}

/// Borderless windows refuse key status by default; the preview needs it
/// for Escape and the keyboard path to its button.
private final class PreviewWindow: NSWindow {
    override var canBecomeKey: Bool {
        true
    }
}
