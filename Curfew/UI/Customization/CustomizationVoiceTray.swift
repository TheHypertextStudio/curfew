import CurfewKit
import SwiftUI

/// Voice pack selector and expandable custom line editor inside the Voice tray.
struct CustomizationVoiceTray: View {
    @Environment(CurfewAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scene: CustomizationScene = .lock
    @Binding var isLinesOpen: Bool
    let onUpdate: ((inout RestAppearanceDraft) -> Void) -> Void
    let onFocusLine: (VoicePack.Line) -> Void

    private func previewLine(for pack: VoicePack) -> String {
        switch scene {
        case .sunrise: pack.gateHeadline
        case .warning: pack.line(.fifteenMinutes)
        case .today: pack.callItADay
        case .lock, .screenSaver: pack.lockedHeadline
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CurfewSpacing.small) {
            HStack(spacing: CurfewSpacing.medium) {
                ForEach(RestAppearancePreferences.Voice.allCases, id: \.self) { choice in
                    let pack = VoicePack(choice)
                    let selected = model.restAppearance.voice == choice
                    StudioTrayCard(isSelected: selected) {
                        onUpdate { $0.voice = choice }
                        CurfewAccessibilityAnnouncer.shared.announce("\(pack.name) voice")
                    } content: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pack.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(SundownPalette.warmWhite)
                            Text("“\(previewLine(for: pack))”")
                                .font(.system(size: 11))
                                .foregroundStyle(SundownPalette.supportingText)
                                .lineLimit(1)
                                .contentTransition(reduceMotion ? .opacity : .interpolate)
                        }
                        .frame(width: 164, alignment: .leading)
                    }
                    .accessibilityLabel("\(pack.name) voice")
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
                Divider()
                    .frame(height: 38)
                    .overlay(SundownPalette.warmWhite.opacity(0.16))
                Button {
                    isLinesOpen.toggle()
                } label: {
                    Label(isLinesOpen ? "Hide lines" : "Edit lines", systemImage: "pencil")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(SundownPalette.warmWhite)
                        .padding(.horizontal, CurfewSpacing.medium)
                        .padding(.vertical, CurfewSpacing.small)
                        .background(
                            SundownPalette.warmWhite.opacity(isLinesOpen ? 0.22 : 0.08),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
            if isLinesOpen {
                ScrollView {
                    VStack(alignment: .leading, spacing: CurfewSpacing.small) {
                        ForEach(VoicePack.Line.allCases, id: \.self) { line in
                            StudioLineEditorRow(
                                line: line,
                                onUpdate: onUpdate,
                                onFocus: onFocusLine
                            )
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 164)
                .scrollIndicators(.hidden)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
    }
}

/// Compact dark-glass copy editor row for rewriting one `VoicePack.Line`.
private struct StudioLineEditorRow: View {
    @Environment(CurfewAppModel.self) private var model
    let line: VoicePack.Line
    let onUpdate: ((inout RestAppearanceDraft) -> Void) -> Void
    let onFocus: (VoicePack.Line) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    private var builtIn: String {
        VoicePack(model.restAppearance.voice).line(line)
    }

    private var isCustom: Bool {
        model.restAppearance.customLines[line] != nil
    }

    var body: some View {
        HStack(spacing: CurfewSpacing.small) {
            Text(RestAppearanceCopy.moment(line))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(SundownPalette.supportingText)
                .frame(width: 152, alignment: .leading)
            TextField("", text: $text, prompt: Text(builtIn).foregroundStyle(.white.opacity(0.42)))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(SundownPalette.warmWhite)
                .focused($focused)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    SundownPalette.warmWhite.opacity(focused ? 0.14 : 0.08),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            Button("Reset") {
                text = ""
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(SundownPalette.supportingText)
            .opacity(isCustom ? 1 : 0)
            .disabled(!isCustom)
        }
        .onAppear { text = model.restAppearance.customLines[line] ?? "" }
        .onChange(of: text) { _, value in
            let clamped = String(value.prefix(VoiceCustomLines.maximumLength))
            if clamped != value {
                text = clamped
                return
            }
            onUpdate { $0.customLines = $0.customLines.setting(line, to: clamped) }
        }
        .onChange(of: focused) { _, isFocused in
            if isFocused {
                onFocus(line)
            }
        }
    }
}
