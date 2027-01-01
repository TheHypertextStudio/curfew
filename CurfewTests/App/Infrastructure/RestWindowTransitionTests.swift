import AppKit
@testable import Curfew
import CurfewKit
import Testing

/// Tests for the GPU-composited mask transition between an open `Today` main
/// window and the covering Lockout/Sunrise window on lock entry and unlock.
@MainActor
struct RestWindowTransitionTests {
    private let mainDisplay = RestDisplay(
        id: 1, frame: NSRect(x: 0, y: 0, width: 1440, height: 900)
    )
    private let sideDisplay = RestDisplay(
        id: 2, frame: NSRect(x: 1440, y: 0, width: 1280, height: 720)
    )

    private func makeWindow(frame: NSRect) -> NSWindow {
        NSWindow(
            contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false
        )
    }

    private func makeCandidate(
        frame: NSRect? = NSRect(x: 180, y: 90, width: 1080, height: 720),
        isVisible: Bool = true,
        isMiniaturized: Bool = false,
        isOnActiveSpace: Bool = true,
        isShowingToday: Bool = true,
        reduceMotion: Bool = false
    ) -> RestWindowCandidate {
        RestWindowCandidate(
            frame: frame, isVisible: isVisible, isMiniaturized: isMiniaturized,
            isOnActiveSpace: isOnActiveSpace, isShowingToday: isShowingToday,
            reduceMotion: reduceMotion
        )
    }

    @Test("resolveTarget rejects Reduce Motion, hidden, minimized, off-Space, or non-Today windows")
    func resolveTargetRejectsIneligibleStates() {
        #expect(RestWindowTransition.resolveTarget(
            makeCandidate(reduceMotion: true), displays: [mainDisplay]
        ) == nil)
        #expect(RestWindowTransition.resolveTarget(
            makeCandidate(frame: nil), displays: [mainDisplay]
        ) == nil)
        #expect(RestWindowTransition.resolveTarget(
            makeCandidate(isVisible: false), displays: [mainDisplay]
        ) == nil)
        #expect(RestWindowTransition.resolveTarget(
            makeCandidate(isMiniaturized: true), displays: [mainDisplay]
        ) == nil)
        #expect(RestWindowTransition.resolveTarget(
            makeCandidate(isOnActiveSpace: false), displays: [mainDisplay]
        ) == nil)
        #expect(RestWindowTransition.resolveTarget(
            makeCandidate(isShowingToday: false), displays: [mainDisplay]
        ) == nil)
        #expect(RestWindowTransition.resolveTarget(
            makeCandidate(frame: NSRect(x: 5000, y: 5000, width: 800, height: 600)),
            displays: [mainDisplay]
        ) == nil)
    }

    @Test("resolveTarget maps a visible Today window into clamped display-local coordinates")
    func resolveTargetMapsDisplayLocalRect() throws {
        let sideFrame = NSRect(x: 1540, y: 50, width: 1080, height: 720)
        let target = try #require(RestWindowTransition.resolveTarget(
            makeCandidate(frame: sideFrame), displays: [mainDisplay, sideDisplay]
        ))
        #expect(target.displayID == 2)
        #expect(target.localRect == NSRect(x: 100, y: 50, width: 1080, height: 670))
        #expect(target.cornerRadius == 16)
    }

    @Test("RestWindowStore morphs only the display holding the target and fades all others")
    func storeMorphsTargetDisplayAndFadesOthers() {
        var morphed: [CGDirectDisplayID] = []
        var faded: [CGDirectDisplayID] = []
        var completions: [@MainActor () -> Void] = []
        let store = RestWindowStore(
            fade: { window, _, done in
                faded.append(window.frame.origin.x == 0 ? 1 : 2)
                completions.append(done)
            },
            morphLeave: { window, target, _, done in
                #expect(window.frame.origin.x == 0)
                morphed.append(target.displayID)
                completions.append(done)
            }
        )
        store.reconcile(displays: [mainDisplay, sideDisplay]) { makeWindow(frame: $0.frame) }
        let target = RestWindowMorphTarget(
            displayID: 1, localRect: NSRect(x: 180, y: 90, width: 1080, height: 720)
        )
        store.leave(duration: 0.4, morphTarget: target)
        #expect(morphed == [1])
        #expect(faded == [2])
        #expect(store.departingCount == 2)
        for done in completions {
            done()
        }
        #expect(store.departingCount == 0)
    }

    @Test("RestWindowStore falls back to alpha fade when morphTarget is nil")
    func storeFallsBackToFadeWithoutTarget() {
        var morphed = 0
        var faded = 0
        let store = RestWindowStore(
            fade: { _, _, done in
                faded += 1
                done()
            },
            morphLeave: { _, _, _, done in
                morphed += 1
                done()
            }
        )
        store.reconcile(displays: [mainDisplay, sideDisplay]) { makeWindow(frame: $0.frame) }
        store.leave(duration: 0.4, morphTarget: nil)
        #expect(morphed == 0)
        #expect(faded == 2)
    }

    private func makeEnvironment(
        target: RestWindowMorphTarget,
        onArrive: @escaping @MainActor () -> Void,
        onMorphLeave: @escaping @MainActor () -> Void,
        onFadeLeave: @escaping @MainActor () -> Void
    ) -> StageEnvironment {
        StageEnvironment(
            presentsWindows: true,
            observesSystem: false,
            displays: { [mainDisplay] },
            isOnActiveSpace: { _ in true },
            isOnScreen: { _ in true },
            orderFront: { _ in },
            makeKey: { _ in },
            isKey: { _ in false },
            isDisplayAwake: { _ in true },
            fade: { _, _, done in
                onFadeLeave()
                done()
            },
            focus: LockoutFocusController.System(
                activate: {},
                unhide: {},
                presentationOptions: { [] },
                setPresentationOptions: { _ in }
            ),
            focusCenter: NotificationCenter(),
            coverage: .inert,
            workspaceCenter: NotificationCenter(),
            mainWindowMorphTarget: { _ in target },
            morphLeave: { _, _, _, done in
                onMorphLeave()
                done()
            },
            morphArrive: { _, _, _ in onArrive() }
        )
    }

    @Test("CoveringLayer triggers morphArrive and morphLeave only when main window shows Today")
    func coveringLayerGatesMorphOnTodaySection() {
        var arriveCalls = 0
        var leaveMorphCalls = 0
        var leaveFadeCalls = 0
        let target = RestWindowMorphTarget(
            displayID: 1, localRect: NSRect(x: 180, y: 90, width: 1080, height: 720)
        )
        let environment = makeEnvironment(
            target: target,
            onArrive: { arriveCalls += 1 },
            onMorphLeave: { leaveMorphCalls += 1 },
            onFadeLeave: { leaveFadeCalls += 1 }
        )
        let layer = CoveringLayer(environment: environment)
        let model = CurfewAppModel.demoModel()
        model.activeWorkspaceSection = .today
        let night = CurfewBeat.curfew(CurfewNight(
            restriction: .lockedUntil(model.currentTime.addingTimeInterval(3600)),
            leadMinutes: 0, panel: .none, holdsEvening: false
        ))
        layer.show(night, model: model)
        #expect(arriveCalls == 1)
        layer.hide()
        #expect(leaveMorphCalls == 1)
        #expect(leaveFadeCalls == 0)

        model.activeWorkspaceSection = .schedule
        layer.show(night, model: model)
        #expect(arriveCalls == 1)
        layer.hide()
        #expect(leaveMorphCalls == 1)
        #expect(leaveFadeCalls == 1)
    }
}
