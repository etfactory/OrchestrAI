import OrchestrAICore
import SwiftUI

struct MainView: View {
    enum Selection: Hashable {
        case newChat(projectID: UUID?)
        case chat(UUID)
        case inbox
    }

    private static let sidebarWidth: CGFloat = 240
    @Bindable var model: AppModel
    private var selection: Selection? { model.selection }

    var body: some View {
        // One plain layout. NavigationSplitView draws the sidebar in a separate system layer,
        // where clicks landed above the rows they were meant for.
        HStack(spacing: 0) {
            Sidebar(model: model, selection: $model.selection)
                .frame(width: Self.sidebarWidth)
                .background(Theme.sidebar.ignoresSafeArea())
            Divider().ignoresSafeArea()
            ZStack {
                Backdrop()
                if case .chat(let id) = selection, let chat = model.library.chat(id) {
                    conversation(chat)
                } else if selection == .inbox {
                    InboxView(model: model)
                } else {
                    welcome
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 820, minHeight: 560)
        .noticeAlert(model)
        .appStyle()
    }

    private var newChatProject: Project? {
        guard case .newChat(let projectID?) = selection else { return nil }
        return model.library.projects.first { $0.id == projectID }
    }

    private var welcome: some View {
        VStack(spacing: 24) {
            FactoryView(pixelSize: 4, isBusy: model.isBusy)
            Text(newChatProject.map { "‘\($0.name)’에서 무엇을 처리할까요?" } ?? "무엇을 처리해 드릴까요?")
                .font(.largeTitle.weight(.medium))
            composer(chatID: nil)
        }
        .padding(32)
    }

    private func conversation(_ chat: Chat) -> some View {
        VStack(spacing: 0) {
            Transcript(model: model, chat: chat, maxWidth: 680)
            composer(chatID: chat.id).padding([.horizontal, .bottom], 20)
        }
        .id(chat.id)
    }

    private func composer(chatID: UUID?) -> some View {
        Composer(
            isWorking: model.activity != nil,
            canCancel: chatID != nil && model.activity?.chatID == chatID,
            onSend: {
                if let id = model.send($0, in: chatID, projectID: newChatProject?.id) { model.selection = .chat(id) }
            },
            onCancel: model.cancel)
            .frame(maxWidth: 680)
    }
}

/// A dark floor lit by a furnace.
private struct Backdrop: View {
    var body: some View {
        ZStack {
            Theme.background
            EllipticalGradient(
                colors: [Color(red: 0.42, green: 0.17, blue: 0.04).opacity(0.55), .clear],
                center: UnitPoint(x: 0.5, y: 0.72), startRadiusFraction: 0, endRadiusFraction: 0.55)
        }
        .ignoresSafeArea()
    }
}
