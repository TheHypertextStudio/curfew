import AppKit
@testable import Curfew
@testable import CurfewKit
import Testing

/// An alert of Curfew's own stops the rest of the app from getting keys and
/// clicks, so a covering screen closes it.
@MainActor
struct OwnDialogsTests {
    private let sunrise = SunriseGateTests()

    @Test("A gate closes Curfew's own dialogs when it opens and on every check")
    func gateClosesDialogs() throws {
        let rig = StageRig()
        let stage = CurfewStage(environment: rig.environment)
        try stage.follow(sunrise.makeModel())
        #expect(rig.dialogCloses > 0)

        let before = rig.dialogCloses
        stage.check()
        #expect(rig.dialogCloses == before + 1)
    }

    @Test("Dialogs stay open while nothing covers the screen")
    func offstageLeavesDialogs() throws {
        let rig = StageRig()
        let model = try sunrise.makeModel()
        model.skipReflection(gate: .morning)
        let stage = CurfewStage(environment: rig.environment)
        stage.follow(model)
        stage.check()
        #expect(rig.dialogCloses == 0)
    }

    @Test("Closing with no dialog open does nothing")
    func nothingOpen() {
        #expect(NSApp.modalWindow == nil)
        OwnDialogs.close()
        #expect(NSApp.modalWindow == nil)
    }

    /// Never on screen, though AppKit runs it like any open dialog.
    private final class HiddenDialog: NSPanel {
        override func order(_: NSWindow.OrderingMode, relativeTo _: Int) {}
        override func orderFront(_: Any?) {}
        override func makeKeyAndOrderFront(_: Any?) {}
        override var isVisible: Bool {
            true
        }
    }

    @Test("A dialog opened from the main queue, as the updater's are, closes from a timer")
    func closesQueuedDialog() async {
        let dialog = HiddenDialog(
            contentRect: NSRect(x: -40000, y: -40000, width: 100, height: 100),
            styleMask: .titled, backing: .buffered, defer: true
        )
        dialog.isReleasedWhenClosed = false
        var taskRan = false
        var taskRanWhileOpen = true
        func after(_ delay: TimeInterval, _ run: @escaping @MainActor () -> Void) {
            RunLoop.main.add(Timer(timeInterval: delay, repeats: false) { _ in
                MainActor.assumeIsolated { run() }
            }, forMode: .common)
        }
        // The timers start with the dialog. Started any earlier, they can run
        // out on a busy Mac before it opens, and then nothing closes it.
        let response = await withCheckedContinuation { done in
            DispatchQueue.main.async {
                after(0.1) { Task { @MainActor in taskRan = true } }
                after(0.4) {
                    taskRanWhileOpen = taskRan
                    OwnDialogs.close()
                }
                done.resume(returning: NSApp.runModal(for: dialog))
            }
        }
        #expect(response == .abort)
        #expect(NSApp.modalWindow == nil)
        #expect(
            !taskRanWhileOpen,
            "Tasks wait for the dialog, so the stage's check must not be one"
        )
    }
}
