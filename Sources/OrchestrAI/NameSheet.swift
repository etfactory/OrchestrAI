import SwiftUI

/// 이름을 묻는다. 입력칸과 두 버튼의 왼쪽 끝과 오른쪽 끝을 맞춘다.
struct NameSheet: View {
    let title: String
    @State var name: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            TextField("이름", text: $name)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background { InputBackdrop(color: .black.opacity(0.35), cornerRadius: 10) { isFocused = true } }
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(isFocused ? Theme.accent : .white.opacity(0.16))
                }
                .focused($isFocused)
                .onSubmit(save)
            HStack(spacing: 10) {
                sheetButton("취소", background: .white.opacity(0.12), foreground: .primary) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                sheetButton("저장", background: Theme.accent, foreground: .black, action: save)
                    .disabled(trimmedName.isEmpty)
                    .opacity(trimmedName.isEmpty ? 0.45 : 1)
            }
        }
        .padding(20)
        .frame(width: 300)
        .onAppear { isFocused = true }
        .appStyle()
    }

    private func sheetButton(
        _ title: String, background: Color, foreground: Color, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.medium)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundStyle(foreground)
                .background(background, in: .rect(cornerRadius: 10))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        onSave(trimmedName)
        dismiss()
    }
}
