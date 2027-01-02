import SwiftUI

/// 이름을 묻는다. 입력칸과 두 버튼의 왼쪽 끝과 오른쪽 끝을 맞춘다.
struct NameSheet: View {
    let title: String
    @State var name: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            SheetField(title: "이름", text: $name, startsFocused: true, onSubmit: save)
            HStack(spacing: 10) {
                SheetButton(title: "취소") { dismiss() }.keyboardShortcut(.cancelAction)
                SheetButton(title: "저장", isMain: true, action: save).disabled(trimmedName.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 300)
        .appStyle()
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        onSave(trimmedName)
        dismiss()
    }
}
