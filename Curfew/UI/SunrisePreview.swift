import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// The Sunrise screen as the person's current settings would show it on their
/// next working morning: the morning sky, the small clock and the gate's
/// first page. Still: it never arms anything, takes focus or records an
/// answer. The Settings pane shows it small; "Preview Sunrise" shows it full size.
struct SunrisePreviewScene: View {
    @Environment(CurfewAppModel.self) private var model

    /// The gate's first page as configured, with last night's real note when
    /// there is one and a sample otherwise, so the note step can be seen.
    private func preview(at date: Date) -> SunriseGateView.Preview {
        let pages = SunriseGate.pages(
            steps: model.sunriseSteps,
            morningPrompts: model.reflectionConfiguration.morningPrompts,
            lastNightNote: model.sunriseLastNightNote ?? "pick up where you stopped.",
            question: model.voice.gateQuestion
        )
        return SunriseGateView.Preview(
            page: pages.first,
            isLastPage: pages.count <= 1,
            date: date
        )
    }

    var body: some View {
        let unlock = model.sunrisePreviewUnlock
        let morningTime = unlock.addingTimeInterval(4 * 60)
        let moment = HorizonMoment(
            now: morningTime,
            dayStart: unlock.addingTimeInterval(-24 * 3600),
            curfew: unlock.addingTimeInterval(-13 * 3600),
            nextUnlock: unlock
        )
        let framed = moment.frame.framedForInteractiveFloor()
        let palette = HorizonPalette(model.restAppearance.palette)
        GeometryReader { geometry in
            let skySize = HorizonGeometry.fullBleedSkySize(for: geometry.size)
            let frames = SunriseGateView.sceneFrames(
                in: geometry.size,
                preset: model.restAppearance.sceneLayout,
                safeInsets: .zero
            )
            let (block, needs) = frames.legibility(
                in: geometry.size,
                skySize: skySize,
                padding: 14
            )
            ZStack {
                HorizonSkyView(frame: framed, isDayRunning: false) { _ in
                    HorizonLegibility.hush(
                        for: framed,
                        size: skySize,
                        block: block,
                        needs: needs,
                        palette: palette
                    )
                }
                .frame(width: skySize.width, height: skySize.height)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                .clipped()
                SunriseGateView(preview: preview(at: morningTime))
            }
            .environment(\.horizonElevation, framed.elevation)
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .allowsHitTesting(false)
    }
}

extension CurfewAppModel {
    /// Day-granular anchor date for Settings previews so they do not
    /// re-evaluate every second on `currentTime`.
    var sunrisePreviewAnchorDate: Date {
        let parts = currentDayToken.split(separator: "-").compactMap { Int($0) }
        if parts.count == 3,
           let anchored = Calendar.current.date(
               from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
           ) {
            return anchored
        }
        return Calendar.current.startOfDay(for: Date())
    }

    /// The next scheduled unlock, or 7:00 AM tomorrow when none is scheduled.
    var sunrisePreviewUnlock: Date {
        if let plan = sunriseWakePlan {
            return plan.holdUntil.addingTimeInterval(-300)
        }
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: currentTime) ?? currentTime
        let minutes = previewUnlockMinutes
        return calendar.date(
            bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: tomorrow
        ) ?? tomorrow
    }

    /// When tomorrow unlocks, in minutes after midnight, for the still
    /// previews. A day off previews 7 AM.
    var previewUnlockMinutes: Int {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: currentTime) ?? currentTime
        let rule = settings.schedule.rule(for: tomorrow, calendar: calendar)
        return rule.isDayOff ? 7 * 60 : rule.unlockMinutes % (24 * 60)
    }
}

/// Shows ``SunrisePreviewScene`` full size in an ordinary window. It never
/// covers other windows at the lock's level, arms enforcement or records an
/// answer, and closes with its button, Escape or the window's close button.
@MainActor
enum SunrisePreviewWindow {
    private static var window: NSWindow?

    static func show(model: CurfewAppModel) {
        window?.close()
        let frame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = NSWindow(
            contentRect: frame, styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = "Sunrise preview"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SunrisePreviewFrame {
            Self.window?.close()
        }.environment(model).curfewTheme(model))
        window.setFrame(frame, display: true)
        window.makeKeyAndOrderFront(nil)
        Self.window = window
    }
}

private struct SunrisePreviewFrame: View {
    let close: () -> Void

    var body: some View {
        SunrisePreviewScene()
            .overlay(alignment: .topTrailing) {
                Button("Close preview", action: close)
                    .buttonStyle(.horizonGlass)
                    .keyboardShortcut(.cancelAction)
                    .padding(CurfewSpacing.xLarge)
            }
            .ignoresSafeArea()
    }
}
