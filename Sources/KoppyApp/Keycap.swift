import SwiftUI

/// A key glyph drawn as a small keycap. `spoken` is what VoiceOver reads.
struct Keycap: View {
    @Environment(\.koppyStyle) private var style
    let glyph: String
    let spoken: String
    var emphasized = false

    var body: some View {
        Text(glyph)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(emphasized ? style.onAccent : style.text)
            .padding(.horizontal, 5)
            .frame(minWidth: 19, minHeight: 19)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(emphasized ? style.accent : style.keycap))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(style.border, lineWidth: 0.5))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
    }
}

/// Keycap plus a short action label. The label fades once the user knows the keys.
struct KeyHint: View {
    @Environment(\.koppyStyle) private var style
    let glyph: String
    let spoken: String
    let label: String
    let showLabel: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Keycap(glyph: glyph, spoken: spoken)
                if showLabel {
                    Text(label)
                        .font(style.font(11))
                        .foregroundStyle(style.secondary)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(label) (\(spoken))")
        .accessibilityLabel(label)
        .accessibilityHint("Shortcut: \(spoken)")
    }
}
