import AppKit
import OrchestrAICore
import SwiftUI

/// 메뉴 막대의 작은 창에서 글을 다듬는 자리.
struct PolishView: View {
    /// 글이 늘어나도 버튼이 움직이지 않도록 높이를 고정한다.
    private static let originalHeight: CGFloat = 90

    @Bindable var model: AppModel
    /// 작은 창을 닫고 글을 고르던 앱으로 돌아간다.
    let goBack: () -> Void

    private var polish: PolishDraft { model.polish }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("글 다듬기").font(.headline)
            editor($model.polish.original).frame(height: Self.originalHeight)
            HStack {
                Picker("방식", selection: Binding(get: { polish.style }, set: model.setPolishStyle)) {
                    ForEach(TextPolisher.Style.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(polish.isWriting)
                if polish.isWriting {
                    Button("중지", action: model.cancel)
                } else {
                    Button("다듬기", action: model.writePolish).disabled(model.activity != nil || polish.original.nonBlank == nil)
                }
            }
            editor($model.polish.text).disabled(polish.isWriting)
            if let problem = polish.problem { Text(problem).font(.caption).foregroundStyle(.red) }
            HStack {
                Text("원래 글은 그대로 있습니다. 돌아가서 ⌘V를 누르면 선택한 글이 바뀝니다.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("복사하고 돌아가기") {
                    NSPasteboard.general.copy(polish.text)
                    goBack()
                }
                .buttonStyle(.borderedProminent)
                .disabled(polish.isWriting || polish.text.nonBlank == nil)
            }
        }
        .padding(14)
    }

    private func editor(_ text: Binding<String>) -> some View {
        TextEditor(text: text)
            .font(.body)
            .scrollContentBackground(.hidden)
            .padding(8)
            .background(.black.opacity(0.35), in: .rect(cornerRadius: 10))
    }
}
