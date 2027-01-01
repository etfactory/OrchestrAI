import AppKit
import OrchestrAICore
import SwiftUI

/// 답장 초안을 쓰고 고쳐서 복사하는 자리.
struct ReplyView: View {
    /// 글이 늘어나도 아래 카드가 밀리지 않도록 높이를 고정한다.
    private static let editorHeight: CGFloat = 170

    let model: AppModel
    let item: MailDigestItem
    let reply: ReplyDraft
    @State private var copiedText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("어떻게 답할까요? (선택) 예: 금요일이 좋다고 해줘", text: binding(\.direction), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .disabled(reply.isWriting)
            HStack {
                if reply.isWriting {
                    Button("중지", action: model.cancel)
                    ProgressView().controlSize(.small)
                    Text(model.activity?.status ?? "").foregroundStyle(.secondary)
                } else {
                    Button(reply.text.isEmpty ? "초안 쓰기" : "다시 쓰기") { model.writeReply(to: item) }
                        .disabled(model.activity != nil)
                }
                Spacer()
                if !reply.previous.isEmpty, !reply.isWriting, reply.previous != reply.text {
                    Button("이전 글과 바꾸기") { model.updateReply(to: item.id) { $0.swapWithPrevious() } }
                }
                if !reply.text.isEmpty, !reply.isWriting {
                    Button(copiedText == reply.text ? "복사했습니다" : "복사", action: copy)
                }
            }
            if let problem = reply.problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
            if reply.isWriting || !reply.text.isEmpty {
                TextEditor(text: binding(\.text))
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: Self.editorHeight)
                    .background(.black.opacity(0.35), in: .rect(cornerRadius: 10))
                    .disabled(reply.isWriting)
                Text("OrchestrAI는 메일을 보내지 않습니다. [ ] 부분을 채운 뒤 복사해서 Mail에 붙여 넣으세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func binding(_ field: WritableKeyPath<ReplyDraft, String>) -> Binding<String> {
        Binding(get: { reply[keyPath: field] }, set: { value in model.updateReply(to: item.id) { $0[keyPath: field] = value } })
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(reply.text, forType: .string)
        copiedText = reply.text
        model.learnHandled(item)
    }
}
