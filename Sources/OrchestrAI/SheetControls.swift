import SwiftUI

/// 작은 창의 입력칸. 창이 열리면 첫 칸에서 바로 입력할 수 있다.
struct SheetField: View {
    let title: String
    @Binding var text: String
    var isSecret = false
    var startsFocused = false
    let onSubmit: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isSecret { SecureField(title, text: $text) } else { TextField(title, text: $text) }
        }
        .textFieldStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background { InputBackdrop(color: .black.opacity(0.35), cornerRadius: 10) { isFocused = true } }
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(isFocused ? Theme.accent : .white.opacity(0.16))
        }
        .focused($isFocused)
        .onSubmit(onSubmit)
        .onAppear { if startsFocused { isFocused = true } }
    }
}

/// 작은 창 아래에 나란히 놓는 버튼.
struct SheetButton: View {
    let title: String
    var isMain = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.medium)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundStyle(isMain ? .black : .primary)
                .background(isMain ? Theme.accent : .white.opacity(0.12), in: .rect(cornerRadius: 10))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
    }
}
