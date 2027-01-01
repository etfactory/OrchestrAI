import SwiftUI

/// The menu bar version: only the conversation.
struct QuickChatView: View {
    let model: AppModel
    let openMainWindow: () -> Void
    @State private var chatID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                LogoView(height: 24)
                Spacer()
                IconButton(title: "새 채팅", systemImage: "square.and.pencil") { chatID = nil }
                IconButton(
                    title: "메인 창 열기", systemImage: "arrow.up.left.and.arrow.down.right", action: openMainWindow)
                IconButton(title: "종료", systemImage: "power") { NSApp.terminate(nil) }
            }
            .padding([.horizontal, .top], 14)

            if model.waitingCount > 0 {
                Button("확인할 메일 \(model.waitingCount)통", systemImage: "tray") {
                    model.selection = .inbox
                    openMainWindow()
                }
                .foregroundStyle(Theme.accent)
                .buttonStyle(HitAreaButtonStyle(horizontalPadding: 14))
                .frame(maxWidth: .infinity, alignment: .leading)
            }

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
        .onChange(of: model.lastMove) { _, move in
            if let move, move.from == chatID { chatID = move.to }
        }
        .noticeAlert(model)
        .appStyle()
    }
}

extension View {
    func appStyle() -> some View {
        tint(Theme.accent).preferredColorScheme(.dark).environment(\.locale, Locale(identifier: "ko_KR"))
    }
}
