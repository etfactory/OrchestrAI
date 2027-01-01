import SwiftUI

/// The menu bar version: only the conversation.
struct QuickChatView: View {
    let model: AppModel
    let openMainWindow: () -> Void
    @State private var chatID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("OrchestrAI").font(.headline)
                Spacer()
                IconButton(title: "새 채팅", systemImage: "square.and.pencil") { chatID = nil }
                IconButton(
                    title: "메인 창 열기", systemImage: "arrow.up.left.and.arrow.down.right", action: openMainWindow)
                IconButton(title: "종료", systemImage: "power") { NSApp.terminate(nil) }
            }
            .padding([.horizontal, .top], 14)

            if let chat = chatID.flatMap(model.library.chat) {
                Transcript(model: model, chat: chat, maxWidth: .infinity)
            } else {
                Text("일정이나 메일을 맡겨 보세요")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Composer(
                isWorking: model.activity != nil,
                canCancel: chatID != nil && model.activity?.chatID == chatID,
                onSend: { chatID = model.send($0, in: chatID) ?? chatID },
                onCancel: model.cancel)
                .padding(12)
        }
        .frame(width: 380, height: 460)
        .background(Theme.background)
        .noticeAlert(model)
        .appStyle()
    }
}

extension View {
    func appStyle() -> some View {
        tint(Theme.accent).preferredColorScheme(.dark).environment(\.locale, Locale(identifier: "ko_KR"))
    }
}
