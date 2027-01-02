import OrchestrAICore
import SwiftUI

struct MainView: View {
    @State private var draft = ""
    @State private var attachment: URL?
    enum Selection: Hashable {
        case newChat(projectID: UUID?)
        case chat(UUID)
        case today
        case inbox
        case documents
        case files
        case watches
        case reports
        case plugins
    }

    private static let sidebarWidth: CGFloat = 240
    @Bindable var model: AppModel
    private var selection: Selection? { model.selection }

    var body: some View {
        // 단순한 배치 하나로 그린다. NavigationSplitView는 사이드바를 별도의 시스템 층에 그려서,
        // 누른 위치가 의도한 줄보다 위로 어긋났다.
        HStack(spacing: 0) {
            Sidebar(model: model, selection: $model.selection)
                .frame(width: Self.sidebarWidth)
                .background(Theme.sidebar.ignoresSafeArea())
            Divider().ignoresSafeArea()
            ZStack {
                Backdrop()
                if case .chat(let id) = selection, let chat = model.library.chat(id) {
                    conversation(chat)
                } else if selection == .today {
                    TodayView(model: model)
                } else if selection == .inbox {
                    InboxView(model: model)
                } else if selection == .documents {
                    DocumentsView(model: model)
                } else if selection == .files {
                    FilesView(model: model)
                } else if selection == .watches {
                    WatchesView(model: model)
                } else if selection == .reports {
                    ReportsView(model: model)
                } else if selection == .plugins {
                    PluginsView(model: model)
                } else {
                    welcome
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) { StorageWarning(model: model, canRestore: true) }
        .frame(minWidth: 820, minHeight: 560)
        .sheet(isPresented: isPresented($model.backupPrompt)) {
            if let prompt = model.backupPrompt { BackupSheet(model: model, prompt: prompt) }
        }
        .noticeAlert(model)
        .appStyle()
    }

    private var newChatProject: Project? {
        guard case .newChat(let projectID?) = selection else { return nil }
        return model.library.projects.first { $0.id == projectID }
    }

    private var welcome: some View {
        VStack(spacing: 24) {
            VStack(spacing: 10) {
                FactoryView(pixelSize: 4, isWorking: model.workStatus != nil, waiting: model.waitingCount)
                factoryCaption
            }
            Text(newChatProject.map { "‘\($0.name)’에서 무엇을 처리할까요?" } ?? "무엇을 처리해 드릴까요?")
                .font(.largeTitle.weight(.medium))
            composer(chatID: nil)
        }
        .padding(32)
    }

    /// 그림이 무엇을 뜻하는지 글로도 알린다.
    private var factoryCaption: some View {
        HStack(spacing: 12) {
            Text(model.workStatus ?? "공장이 쉬고 있습니다").foregroundStyle(.secondary)
            if model.waitingCount > 0 {
                Button("확인을 기다리는 상자 \(model.waitingCount)개") { model.selection = .inbox }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
            }
        }
        .font(.callout)
    }

    private func conversation(_ chat: Chat) -> some View {
        VStack(spacing: 0) {
            Transcript(model: model, chat: chat, maxWidth: 680)
            composer(chatID: chat.id).padding([.horizontal, .bottom], 20)
        }
        .id(chat.id)
    }

    private func composer(chatID: UUID?) -> some View {
        ChatComposer(
            model: model, chatID: chatID, projectID: newChatProject?.id, draft: $draft, attachment: $attachment
        ) { model.selection = .chat($0) }
            .frame(maxWidth: 680)
    }
}

/// 용광로 불빛이 비치는 어두운 바닥.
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
