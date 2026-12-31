import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Direct-manipulation overlays and the Sunrise preview surface for
/// ``CustomizationLiveCanvas``.
extension CustomizationLiveCanvas {
    var celestialDragOverlay: some View {
        GeometryReader { proxy in
            let framed = resolvedFrame.framedForInteractiveFloor()
            let skySize = HorizonGeometry.fullBleedSkySize(for: proxy.size)
            let isSun = framed.sunWeight >= framed.moonWeight
            let body = isSun ? framed.sun : framed.moon
            let bodyPoint = CGPoint(
                x: min(max(body.x * skySize.width, 64), max(64, proxy.size.width - 64)),
                y: min(
                    max((1 - body.y) * skySize.height, safeInsets.top + 36),
                    max(safeInsets.top + 36, proxy.size.height - safeInsets.bottom - 36)
                )
            )
            ZStack {
                Circle()
                    .strokeBorder(
                        SundownPalette.warmWhite.opacity(isDraggingCelestial ? 0.55 : 0),
                        lineWidth: 1.5
                    )
                    .frame(width: 84, height: 84)
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { value in
                                isDraggingCelestial = true
                                let progress = min(
                                    0.99,
                                    max(0, Double(value.location.x / max(1, proxy.size.width)))
                                )
                                let nextHour = progress * 24.0
                                let previous = Int(studio.displayHour / 6.0)
                                let current = Int(nextHour / 6.0)
                                if current != previous {
                                    celestialDetent += 1
                                }
                                studio.scrubHour = nextHour
                            }
                            .onEnded { _ in isDraggingCelestial = false }
                    )
                if isDraggingCelestial {
                    Text(studio.formattedScrubTime(
                        near: model.currentTime,
                        unlockMinutes: model.previewUnlockMinutes
                    ))
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(SundownPalette.warmWhite)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .nightPanel(cornerRadius: 12)
                    .offset(y: -52)
                    .allowsHitTesting(false)
                }
            }
            .position(bodyPoint)
        }
    }

    func openInlineHeadline(_ line: VoicePack.Line) {
        inlineHeadlineDraft = model.restAppearance.customLines[line]
            ?? VoicePack(model.restAppearance.voice).line(line)
        studio.inlineEditingLine = line
    }

    func inlineHeadlineEditor(for line: VoicePack.Line) -> some View {
        HStack(spacing: CurfewSpacing.small) {
            TextField(
                VoicePack(model.restAppearance.voice).line(line),
                text: $inlineHeadlineDraft
            )
            .textFieldStyle(.plain)
            .sundownFont(.title, size: 15)
            .foregroundStyle(SundownPalette.warmWhite)
            .focused($inlineHeadlineFocused)
            .frame(width: 280)
            .onSubmit { saveInlineHeadline(line) }
            .onExitCommand { studio.inlineEditingLine = nil }
            Button("Save") { saveInlineHeadline(line) }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SundownPalette.warmWhite)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(SundownPalette.emberDeep, in: Capsule())
            Button("Cancel") { studio.inlineEditingLine = nil }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SundownPalette.supportingText)
        }
        .padding(.horizontal, CurfewSpacing.medium)
        .padding(.vertical, CurfewSpacing.small + 2)
        .nightPanel(cornerRadius: 18)
        .onAppear { inlineHeadlineFocused = true }
    }

    private func saveInlineHeadline(_ line: VoicePack.Line) {
        let clamped = String(inlineHeadlineDraft.prefix(VoiceCustomLines.maximumLength))
        onUpdate { $0.customLines = $0.customLines.setting(line, to: clamped) }
        studio.inlineEditingLine = nil
    }
}

/// Full-bleed Sunrise preview used inside the customization studio so the
/// scrubbed sky time updates smoothly behind the real Sunrise composer.
struct SunriseGatePreviewCanvas: View {
    @Environment(CurfewAppModel.self) private var model
    let date: Date
    let frame: HorizonFrame
    var safeInsets: HorizonSceneLayout.Insets = .zero
    let clockNamespace: Namespace.ID

    private var preview: SunriseGateView.Preview {
        let sampleNote = SunriseEveningNote(
            text: "Pick up the billing migration at the retry test.",
            recordedAt: date.addingTimeInterval(-13 * 3600),
            ratingValue: 4,
            ratingScale: 5,
            mood: .good
        )
        let pages = SunriseGate.pages(
            steps: model.sunriseSteps,
            morningPrompts: model.reflectionConfiguration.morningPrompts,
            eveningNote: sampleNote,
            question: model.voice.gateQuestion
        )
        return SunriseGateView.Preview(
            page: pages.first,
            isLastPage: pages.count <= 1,
            date: date
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let framed = frame.framedForInteractiveFloor()
            let skySize = HorizonGeometry.fullBleedSkySize(for: proxy.size)
            let frames = SunriseGateView.sceneFrames(
                in: proxy.size, preset: model.restAppearance.sceneLayout, safeInsets: safeInsets
            )
            let (block, needs) = frames.legibility(in: proxy.size, skySize: skySize, padding: 14)
            let palette = HorizonPalette(model.restAppearance.palette)
            ZStack {
                HorizonSkyView(frame: framed, isDayRunning: false) { _ in
                    HorizonLegibility.hush(
                        for: framed, size: skySize, block: block, needs: needs, palette: palette
                    )
                }
                .frame(width: skySize.width, height: skySize.height)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                .clipped()
                SunriseGateView(
                    preview: preview, clockNamespace: clockNamespace, safeInsets: safeInsets
                )
                .allowsHitTesting(false)
            }
            .environment(\.horizonElevation, framed.elevation)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}
