import AppKit
import CurfewAtmosphere
import CurfewKit
import SwiftUI

/// Evening reflection note surface shown inside Sunrise. At rest it displays
/// the real day/timestamp (`Yesterday · 6:02 PM` or `Friday · 6:02 PM`) plus a
/// single truncated line so the user sees what they planned without dumping a
/// multi-line note into the top-level view. Clicking or pressing `⌘I` expands
/// the full scrollable note with `Use today`, `Copy`, and `Close`.
struct SunriseEveningNoteCard: View {
    let note: SunriseEveningNote
    let now: Date
    let canApplyToPrompt: Bool
    var glassNamespace: Namespace.ID?
    @Binding var isExpanded: Bool
    var onUseToday: (String) -> Void
    var onClose: () -> Void

    @State private var isHovered = false
    @State private var didCopy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            if isExpanded {
                expandedCard
            } else {
                collapsedRow
            }
        }
        .animation(
            CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion),
            value: isExpanded
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: isHovered
        )
        .animation(
            CurfewMotion.animation(.microFeedback, reduceMotion: reduceMotion),
            value: didCopy
        )
        .task(id: didCopy) {
            guard didCopy else { return }
            try? await Task.sleep(for: .milliseconds(1500))
            didCopy = false
        }
    }

    private var collapsedRow: some View {
        Button {
            withAnimation(CurfewMotion.animation(.panelReveal, reduceMotion: reduceMotion)) {
                isExpanded = true
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                metaHeader(showsChevron: true)
                Text(note.text)
                    .sundownFont(.strong, size: 15)
                    .foregroundStyle(SundownPalette.warmWhite)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, CurfewSpacing.xSmall)
            .padding(.vertical, CurfewSpacing.xSmall)
            .background(
                SundownPalette.warmWhite.opacity(isHovered ? 0.06 : 0),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("i", modifiers: .command)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(note.dayLabel(relativeTo: now)). \(note.text)")
        .accessibilityHint("Expands the full evening note.")
        .accessibilityIdentifier("sunrise-last-night")
    }

    private var expandedCard: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.medium) {
            metaHeader(showsChevron: false)

            ViewThatFits(in: .vertical) {
                noteBodyText
                ScrollView { noteBodyText }
                    .frame(maxHeight: 140)
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
            }

            actionRow
        }
        .padding(.horizontal, CurfewSpacing.xSmall)
        .padding(.vertical, CurfewSpacing.xSmall)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sunrise-last-night")
    }

    private var noteBodyText: some View {
        Text(note.text)
            .sundownFont(.body, size: 16)
            .lineSpacing(4)
            .foregroundStyle(SundownPalette.warmWhite)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private func metaHeader(showsChevron: Bool) -> some View {
        HStack(spacing: 6) {
            HorizonSymbol.lastNight.image
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(SundownPalette.supportingText)
            Text(note.dayLabel(relativeTo: now))
                .sundownFont(.strong, size: 12)
                .foregroundStyle(SundownPalette.supportingText)
            Spacer(minLength: 8)
            if let summary = metadataSummary {
                Text(summary)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(SundownPalette.supportingText)
                    .monospacedDigit()
            }
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(SundownPalette.supportingText.opacity(0.8))
            }
        }
    }

    private var metadataSummary: String? {
        var parts: [String] = []
        if let mood = note.mood {
            parts.append(ReflectionFormView.moodLabel(mood))
        }
        if let rating = note.ratingValue, let scale = note.ratingScale {
            parts.append("\(rating)/\(scale)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private var actionRow: some View {
        HStack(spacing: CurfewSpacing.small) {
            if canApplyToPrompt {
                Button {
                    onUseToday(note.text)
                } label: {
                    Text("Use today")
                        .sundownFont(.button, size: 13)
                        .foregroundStyle(SundownPalette.warmWhite)
                        .padding(.horizontal, CurfewSpacing.medium)
                        .padding(.vertical, 6)
                        .background(SundownPalette.emberDeep.opacity(0.9), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sunrise-note-use-today")
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(note.text, forType: .string)
                didCopy = true
            } label: {
                Text(didCopy ? "Copied" : "Copy")
                    .sundownFont(.button, size: 13)
                    .foregroundStyle(SundownPalette.warmWhite.opacity(0.88))
                    .padding(.horizontal, CurfewSpacing.medium)
                    .padding(.vertical, 6)
                    .background(SundownPalette.warmWhite.opacity(0.10), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sunrise-note-copy")
            Spacer(minLength: 0)
            Button("Close", action: onClose)
                .buttonStyle(.plain)
                .sundownFont(.button, size: 13)
                .foregroundStyle(SundownPalette.supportingText)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("sunrise-note-close")
        }
    }
}
