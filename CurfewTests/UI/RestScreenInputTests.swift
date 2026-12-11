@testable import Curfew
import Testing

/// A covering scene takes clicks and typing whether or not its reveal has
/// run, so a reveal that never happens cannot leave a gate that ignores input.
@MainActor
struct RestScreenInputTests {
    @Test("The scene takes input before its reveal has run")
    func inputBeforeReveal() {
        let display = DisplayReveal()
        #expect(RestScreenView.acceptsInput(isPreview: false, isAmbient: false, display: display))
    }

    @Test("A preview and the screen saver handoff take no input")
    func previewAndAmbientTakeNoInput() {
        let display = DisplayReveal()
        display.isVisible = true
        #expect(!RestScreenView.acceptsInput(isPreview: true, isAmbient: false, display: display))
        #expect(!RestScreenView.acceptsInput(isPreview: false, isAmbient: true, display: display))
    }
}
