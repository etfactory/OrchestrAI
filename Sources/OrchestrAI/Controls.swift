import SwiftUI

/// Makes the whole padded area clickable, not only the drawn pixels, and dims the label on hover.
struct HitAreaButtonStyle: ButtonStyle {
    var minSize: CGFloat = 30
    var horizontalPadding: CGFloat = 0
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, horizontalPadding)
            .frame(minWidth: minSize, minHeight: minSize)
            .contentShape(.rect)
            .opacity(labelOpacity(isPressed: configuration.isPressed))
            .onHover { isHovered = $0 }
    }

    private func labelOpacity(isPressed: Bool) -> Double {
        guard isEnabled else { return 0.4 }
        return isPressed ? 0.4 : isHovered ? 0.6 : 1
    }
}

struct IconButton: View {
    let title: String
    let systemImage: String
    var font: Font = .body
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(font)
            .foregroundStyle(Theme.accent)
            .buttonStyle(HitAreaButtonStyle())
            .help(title)
    }
}

/// The box behind a text field. The field itself is only one line tall,
/// so clicking anywhere in the box starts typing.
struct InputBackdrop: View {
    let color: Color
    let cornerRadius: CGFloat
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            RoundedRectangle(cornerRadius: cornerRadius).fill(color).contentShape(.rect(cornerRadius: cornerRadius))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityHidden(true)
    }
}
