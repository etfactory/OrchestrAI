import OrchestrAICore
import SwiftUI

/// 메뉴 막대용 화면. 대화나 결정을 기다리는 메일을 보여 준다.
struct QuickChatView: View {
    enum Tab { case chat, inbox, polish }

    private static let maxBadgeCount = 99

    let model: AppModel
    let openMainWindow: () -> Void
    let goBack: () -> Void
    @State private var chatID: UUID?
    @State private var draft = ""
    @State private var attachment: URL?

    var body: some View {
        VStack(spacing: 0) {
            StorageWarning(model: model)
            HStack {
                LogoView(height: 24)
                Spacer()
                let isPolishing = model.quickTab == .polish
                IconButton(title: isPolishing ? "채팅으로 돌아가기" : "글 다듬기", systemImage: "wand.and.stars") {
                    model.quickTab = isPolishing ? .chat : .polish
                }
                inboxButton
                IconButton(title: "새 채팅", systemImage: "square.and.pencil") {
                    chatID = nil
                    model.quickTab = .chat
                }
                IconButton(
                    title: "메인 창 열기", systemImage: "arrow.up.left.and.arrow.down.right", action: openMainWindow)
                IconButton(title: "종료", systemImage: "power") { NSApp.terminate(nil) }
            }
            .padding([.horizontal, .top], 14)

            switch model.quickTab {
            case .chat: conversation
            case .polish: PolishView(model: model, goBack: goBack)
            case .inbox: InboxView(model: model, isCompact: true, openMainWindow: openMainWindow).id(model.quickOpenCount)
            }
        }
        .frame(width: 380, height: 460)
        .background(Theme.background)
        .onChange(of: model.lastMove) { _, move in
            if let move, move.from == chatID { chatID = move.to }
        }
        .noticeAlert(model)
        .appStyle()
    }

    /// 승인함을 열고, 다시 누르면 대화로 돌아간다.
    private var inboxButton: some View {
        let isOpen = model.quickTab == .inbox
        let count = model.waitingCount
        return IconButton(
            title: isOpen ? "채팅으로 돌아가기" : count > 0 ? "승인함 열기, \(count)건 대기 중" : "승인함 열기",
            systemImage: isOpen ? "bell.fill" : "bell"
        ) { model.quickTab = isOpen ? .chat : .inbox }
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Text(count > Self.maxBadgeCount ? "\(Self.maxBadgeCount)+" : "\(count)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 15, minHeight: 15)
                        .background(.red, in: .capsule)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    @ViewBuilder private var conversation: some View {
        if let chat = chatID.flatMap(model.library.chat) {
            Transcript(model: model, chat: chat, maxWidth: .infinity)
        } else {
            Text("일정이나 메일을 맡겨 보세요")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        ChatComposer(model: model, chatID: chatID, draft: $draft, attachment: $attachment) { chatID = $0 }.padding(12)
    }
}

extension View {
    func appStyle() -> some View {
        tint(Theme.accent).preferredColorScheme(.dark).environment(\.locale, .korean)
    }
}
