import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Production One Thing control using the C + D hybrid ("Borderless Commitment
/// Token"): it floats directly on the Horizon sky at rest without a dark lozenge
/// shell so it never reads like a button next to `15 more minutes` or `End day`.
/// Hovering fades in a quiet glass halo while a fixed trailing slot prevents
/// horizontal reflow jitter.
struct OneThingView: View {
    var oneThing: TodayOneThing?
    var size: CGFloat
    var voice: VoicePack
    var editTrigger = 0
    /// Forces the inline editor open for snapshot verification.
    var startsEditing = false
    /// Forces hover halo visibility for snapshot verification.
    var previewHovered = false
    /// Expands the resting row to fill its offered width.
    var stretchesWidth = false
    var onDone: (Bool) -> Void
    var onSave: (String) -> Bool

    @State var draft = ""
    @State var isEditing = false
    @State private var isHovered = false
    @State var showOverflow = false
    @State private var sparkBurstID = 0
    @State var sparkProgress: Double = 1
    @State var didCopy = false
    @FocusState var fieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    static let softLimit = 80
    static let hardLimit = 140
    private static let overflowThreshold = 78

    init(
        oneThing: TodayOneThing?,
        size: CGFloat,
        voice: VoicePack,
        editTrigger: Int = 0,
        startsEditing: Bool = false,
        previewHovered: Bool = false,
        stretchesWidth: Bool = false,
        onDone: @escaping (Bool) -> Void,
        onSave: @escaping (String) -> Bool
    ) {
        self.oneThing = oneThing
        self.size = size
        self.voice = voice
        self.editTrigger = editTrigger
        self.startsEditing = startsEditing
        self.previewHovered = previewHovered
        self.stretchesWidth = stretchesWidth
        self.onDone = onDone
        self.onSave = onSave
        _isEditing = State(initialValue: startsEditing)
        _draft = State(initialValue: startsEditing ? (oneThing?.text ?? "") : "")
    }

    private var hovered: Bool {
        isHovered || previewHovered
    }

    var body: some View {
        Group {
            if isEditing {
                inlineEditor
            } else if let oneThing {
                restingRow(oneThing)
            } else {
                emptyRow
            }
        }
        .onHover { isHovered = $0 }
        .onChange(of: editTrigger) { _, _ in beginEditing() }
        .onChange(of: didCopy) { _, copied in
            guard copied else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(1400))
                didCopy = false
            }
        }
        .sensoryFeedback(.success, trigger: sparkBurstID)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isEditing
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: hovered
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: oneThing?.isDone
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: oneThing == nil
        )
    }

    private var emptyRow: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button(action: beginEditing) {
            HStack(spacing: CurfewSpacing.medium) {
                dashedRing
                Text(voice.gateQuestion)
                    .sundownFont(.title, size: size)
                    .foregroundStyle(SundownPalette.warmWhite.opacity(hovered ? 0.92 : 0.72))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("⌘T")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SundownPalette.warmWhite.opacity(hovered ? 0.72 : 0.45))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        SundownPalette.warmWhite.opacity(hovered ? 0.14 : 0.08),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            }
            .padding(.horizontal, hovered ? CurfewSpacing.medium : 0)
            .padding(.vertical, hovered ? CurfewSpacing.small + 2 : 4)
            .background(SundownPalette.warmWhite.opacity(hovered ? 0.10 : 0), in: shape)
            .overlay {
                if hovered || contrast == .increased {
                    haloBorder(shape: shape)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(voice.gateQuestion)
        .accessibilityHint("Opens the editor to set today's one thing.")
    }

    private func restingRow(_ item: TodayOneThing) -> some View {
        let normalized = Self.normalizedText(item.text)
        let isUnbreakable = !normalized.contains(" ") && normalized.count > 28
        let isLong = normalized.count > Self.overflowThreshold
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return HStack(alignment: .center, spacing: CurfewSpacing.medium) {
            tokenButton(item)
            restingLabel(item, normalized: normalized, isUnbreakable: isUnbreakable, isLong: isLong)
            if stretchesWidth {
                Spacer(minLength: 0)
            }
            if isLong || stretchesWidth {
                trailingSlot(item, isLong: isLong)
            }
        }
        .padding(.horizontal, hovered || showOverflow || stretchesWidth ? CurfewSpacing.medium : 0)
        .padding(.vertical, hovered || showOverflow || stretchesWidth ? CurfewSpacing.small + 2 : 4)
        .padding(.trailing, !isLong && !stretchesWidth && hovered ? 28 : 0)
        .overlay(alignment: .trailing) {
            if !isLong, !stretchesWidth, hovered {
                trailingSlot(item, isLong: false)
                    .padding(.trailing, CurfewSpacing.small)
                    .transition(.opacity)
            }
        }
        .background(
            SundownPalette.warmWhite.opacity(hovered || showOverflow ? 0.10 : 0),
            in: shape
        )
        .overlay {
            if hovered || showOverflow || contrast == .increased {
                haloBorder(shape: shape)
            }
        }
        .popover(isPresented: $showOverflow, arrowEdge: .top) {
            overflowPopover(item, text: normalized)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(normalized)
        .accessibilityValue(item.isDone ? "Done" : "Not done")
        .accessibilityHint(item.isDone ? "Marks it not done." : "Marks it done.")
        .accessibilityAction(named: "Edit today's one thing", beginEditing)
    }
}

extension OneThingView {
    private func restingLabel(
        _ item: TodayOneThing, normalized: String, isUnbreakable: Bool, isLong: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(normalized)
                .sundownFont(.title, size: size)
                .foregroundStyle(SundownPalette.warmWhite.opacity(item.isDone ? 0.72 : 1.0))
                .strikethrough(item.isDone, color: SundownPalette.warmWhite.opacity(0.62))
                .lineLimit(2)
                .truncationMode(isUnbreakable ? .middle : .tail)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture(count: 2) { beginEditing() }
                .onTapGesture {
                    if isLong {
                        showOverflow = true
                    } else {
                        toggle(item)
                    }
                }
            if item.isDone {
                Text("Done")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SundownPalette.glow.opacity(0.92))
                    .transition(.opacity)
            }
        }
    }

    private func haloBorder(shape: RoundedRectangle) -> some View {
        shape.strokeBorder(
            SundownPalette.warmWhite.opacity(contrast == .increased ? 0.55 : 0.22),
            lineWidth: 0.75
        )
    }

    private func tokenButton(_ item: TodayOneThing) -> some View {
        Button {
            toggle(item)
        } label: {
            ZStack {
                if !reduceMotion, sparkProgress < 1 {
                    emberSparks(progress: sparkProgress)
                }
                Circle()
                    .fill(
                        item.isDone
                            ? SundownPalette.emberDeep
                            : SundownPalette.warmWhite.opacity(hovered ? 0.14 : 0)
                    )
                    .frame(width: 26, height: 26)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                item.isDone
                                    ? SundownPalette.glow.opacity(0.75)
                                    : SundownPalette.warmWhite.opacity(0.88),
                                lineWidth: item.isDone ? 1.25 : 1.75
                            )
                    }
                if item.isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SundownPalette.warmWhite)
                        .transition(
                            reduceMotion ? .opacity : .scale(scale: 0.55).combined(with: .opacity)
                        )
                }
            }
            .frame(width: 28, height: 28)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: item.isDone
        )
        .accessibilityLabel(item.isDone ? "Mark not done" : "Mark done")
    }

    private var dashedRing: some View {
        Circle()
            .strokeBorder(
                SundownPalette.warmWhite.opacity(hovered ? 0.78 : 0.52),
                style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])
            )
            .frame(width: 26, height: 26)
    }

    private func trailingSlot(_: TodayOneThing, isLong: Bool) -> some View {
        ZStack {
            if isLong {
                Button {
                    showOverflow = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(SundownPalette.warmWhite.opacity(hovered ? 0.88 : 0.62))
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Read full note")
            } else {
                Button(action: beginEditing) {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SundownPalette.warmWhite.opacity(hovered ? 0.85 : 0))
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(hovered)
                .accessibilityLabel("Edit today's one thing")
            }
        }
        .frame(width: 24, height: 24)
    }

    func toggle(_ item: TodayOneThing) {
        let next = !item.isDone
        onDone(next)
        if next, !reduceMotion {
            sparkBurstID += 1
            sparkProgress = 0
            withAnimation(CurfewMotion.animation(.clockMorph, reduceMotion: reduceMotion)) {
                sparkProgress = 1
            }
        }
    }

    func beginEditing() {
        guard !isEditing else {
            fieldFocused = true
            return
        }
        draft = oneThing?.text ?? ""
        // The field isn't on screen yet. It takes the cursor when it appears.
        isEditing = true
    }

    func cancelEditing() {
        draft = ""
        isEditing = false
    }

    func commitDraft(allowEmptyClear: Bool) {
        let trimmed = Self.normalizedText(draft)
        if trimmed.isEmpty, !allowEmptyClear {
            isEditing = false
            return
        }
        if onSave(trimmed) {
            draft = ""
            isEditing = false
        }
    }

    /// Collapses pasted newlines and repeated spaces so the resting surface
    /// always shows one clean intention line without layout explosions.
    static func normalizedText(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
    }
}
