import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Overflow popover, inline multi-line editor, and radial spark burst helpers
/// for ``OneThingView``.
extension OneThingView {
    func overflowPopover(_ item: TodayOneThing, text: String) -> some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
            Text("Today's one thing")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(SundownPalette.supportingText)
            Text(text)
                .sundownFont(.body, size: 15)
                .lineSpacing(3)
                .foregroundStyle(SundownPalette.warmWhite)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            HStack(spacing: CurfewSpacing.small) {
                Button(item.isDone ? "Mark open" : "Mark done") {
                    toggle(item)
                    showOverflow = false
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SundownPalette.warmWhite)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(SundownPalette.emberDeep, in: Capsule())

                Button("Edit") {
                    showOverflow = false
                    beginEditing()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SundownPalette.warmWhite.opacity(0.9))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(SundownPalette.warmWhite.opacity(0.12), in: Capsule())

                Button(didCopy ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    didCopy = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SundownPalette.warmWhite.opacity(0.9))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(SundownPalette.warmWhite.opacity(0.12), in: Capsule())
            }
        }
        .padding(CurfewSpacing.medium)
        .frame(width: 320, alignment: .leading)
        .nightPanel(cornerRadius: 18)
    }

    var inlineEditor: some View {
        let count = draft.trimmingCharacters(in: .whitespacesAndNewlines).count
        let overSoft = count > Self.softLimit
        return VStack(alignment: .leading, spacing: CurfewSpacing.small) {
            TextField(
                voice.gateQuestion,
                text: $draft,
                prompt: Text(voice.gateQuestion)
                    .foregroundStyle(SundownPalette.warmWhite.opacity(0.54)),
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .lineLimit(1 ... 3)
            .fixedSize(horizontal: false, vertical: true)
            .focused($fieldFocused)
            .background {
                if !startsEditing {
                    FieldCursor()
                }
            }
            .sundownFont(.title, size: max(16, size - 1))
            .foregroundStyle(SundownPalette.warmWhite)
            .onChange(of: draft) { _, value in
                if value.count > Self.hardLimit {
                    draft = String(value.prefix(Self.hardLimit))
                }
            }
            .onChange(of: fieldFocused) { wasFocused, isFocused in
                if wasFocused, !isFocused, isEditing {
                    commitDraft(allowEmptyClear: false)
                }
            }
            .onSubmit { commitDraft(allowEmptyClear: true) }
            .onExitCommand { cancelEditing() }
            .accessibilityLabel(voice.gateQuestion)

            HStack(spacing: CurfewSpacing.small) {
                Text(
                    overSoft
                        ? "\(count) of \(Self.hardLimit) — keep it to one thing"
                        : "\(count) of \(Self.hardLimit)"
                )
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(
                    overSoft ? SundownPalette.glow : SundownPalette.supportingText
                )
                Spacer(minLength: 4)
                if oneThing != nil {
                    editorChip("Clear", prominent: false) {
                        _ = onSave("")
                        draft = ""
                        isEditing = false
                    }
                    .transition(.opacity)
                }
                editorChip("Cancel", prominent: false, action: cancelEditing)
                editorChip("Save", prominent: true) { commitDraft(allowEmptyClear: true) }
            }
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: overSoft
            )
            .animation(
                CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
                value: oneThing != nil
            )
        }
        .padding(.horizontal, CurfewSpacing.medium)
        .padding(.vertical, CurfewSpacing.medium)
        .nightPanel(cornerRadius: 20)
    }

    func editorChip(
        _ title: String, prominent: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SundownPalette.warmWhite.opacity(prominent ? 1 : 0.86))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    prominent ? SundownPalette.emberDeep : SundownPalette.warmWhite.opacity(0.12),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    func emberSparks(progress: Double) -> some View {
        Canvas { context, canvasSize in
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let count = 8
            for index in 0 ..< count {
                let angle = Double(index) * (2 * .pi / Double(count)) + 0.2
                let distance = 12 + progress * 20
                let radius = max(0.4, (1 - progress) * 2.6)
                let sparkX = center.x + cos(angle) * distance
                let sparkY = center.y + sin(angle) * distance
                let color = (index.isMultiple(of: 2)
                    ? SundownPalette.glow
                    : SundownPalette.emberDeep
                ).opacity(1 - progress)
                let rect = CGRect(
                    x: sparkX - radius, y: sparkY - radius,
                    width: radius * 2, height: radius * 2
                )
                context.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
        .frame(width: 68, height: 68)
        .allowsHitTesting(false)
    }
}
