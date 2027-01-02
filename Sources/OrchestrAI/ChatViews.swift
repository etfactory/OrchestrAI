import OrchestrAICore
import SwiftUI

/// 메인 창과 메뉴 막대가 함께 쓰는 메시지 목록.
struct Transcript: View {
    private static let endID = "end"
    /// 메일과 일정 채팅은 계속 길어지므로, 더 보겠다고 하기 전에는 최근 부분만 그린다.
    private static let pageSize = 40
    let model: AppModel
    let chat: Chat
    let maxWidth: CGFloat
    @State private var visibleCount = Self.pageSize

    private var messages: [ChatMessage] { chat.messages.suffix(visibleCount) + (activity?.partial.map { [$0] } ?? []) }

    /// 그날의 첫 메시지 위에 날짜를 붙인다.
    private var dayStarts: Set<UUID> {
        let calendar = Calendar.current
        let isNewDay = zip(messages, messages.dropFirst()).filter { !calendar.isDate($0.date, inSameDayAs: $1.date) }
        return Set(isNewDay.map(\.1.id) + messages.prefix(1).map(\.id))
    }

    private var activity: AppModel.Activity? {
        model.activity.flatMap { $0.chatID == chat.id ? $0 : nil }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if chat.messages.count > visibleCount {
                        Button("이전 내용 보기") { visibleCount += Self.pageSize }
                            .buttonStyle(HitAreaButtonStyle())
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                    let dayStarts = dayStarts
                    ForEach(messages) { message in
                        if dayStarts.contains(message.id) {
                            Text(message.date.formatted(.dateTime.month().day().weekday()))
                                .font(.caption).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                        MessageRow(
                            model: model, chatID: chat.id, message: message, isLive: message.id == activity?.partial?.id)
                    }
                    if let activity { ActivityRow(status: activity.status) }
                    Color.clear.frame(height: 1).id(Self.endID)
                }
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
                .padding(16)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.messages.count) { withAnimation { proxy.scrollTo(Self.endID, anchor: .bottom) } }
        }
    }
}

struct ActivityRow: View {
    let status: String

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            FactoryView(pixelSize: 1, isWorking: true)
            Text(status).foregroundStyle(.secondary)
        }
    }
}

private struct MessageRow: View {
    let model: AppModel
    let chatID: UUID
    let message: ChatMessage
    /// 아직 쓰는 중인 답.
    let isLive: Bool

    var body: some View {
        content.frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
    }

    @ViewBuilder private var content: some View {
        switch message.content {
        case .text(let text) where message.role == .user:
            Text(text)
                .textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Theme.surface, in: .rect(cornerRadius: 16))
                .padding(.leading, 40)
        case .text(let text):
            Text(text).textSelection(.enabled)
        case .event(let draft, let status):
            EventView(
                model: model, location: EventLocation(chatID: chatID, messageID: message.id),
                event: EventProposal(draft: draft, status: status))
        case .digest(let items, let totalCount):
            DigestCard(
                model: model, chatID: chatID, messageID: message.id, items: items, totalCount: totalCount, isLive: isLive)
        case .documents(let text, let sources):
            DocumentAnswerView(model: model, text: text, sources: sources)
        case .memo(let memo):
            MemoCard(model: model, chatID: chatID, messageID: message.id, memo: memo, isLive: isLive)
        case .failure(let text):
            Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled)
        }
    }
}

/// 채팅 하나의 입력창. 첫 요청으로 새로 시작할 채팅에도 쓴다.
struct ChatComposer: View {
    let model: AppModel
    let chatID: UUID?
    var projectID: UUID?
    /// 아직 보내지 않은 글. 입력창이 잠시 사라져도 남도록 부모 화면이 보관한다.
    @Binding var draft: String
    /// 다음 요청과 함께 보낼 파일. 같은 이유로 부모 화면이 보관한다.
    @Binding var attachment: URL?
    /// 요청을 담고 있는 채팅을 전달받는다.
    let onSent: (UUID) -> Void
    /// 입력창 위에 카드로 펼친 플러그인.
    @State private var openPluginID: String?

    private var openPlugin: InstalledPlugin? { model.activePlugins.first { $0.id == openPluginID } }

    var body: some View {
        VStack(spacing: 10) {
            if let openPlugin {
                PluginCard(model: model, plugin: openPlugin)
                    .overlay(alignment: .topTrailing) {
                        IconButton(title: "카드 닫기", systemImage: "xmark") { openPluginID = nil }.padding(6)
                    }
            }
            composer
        }
        .dropDestination(for: URL.self) { files, _ in
            guard let file = files.first(where: \.isFileURL) else { return false }
            attachment = file
            return true
        }
    }

    private func run(_ plugin: InstalledPlugin) {
        openPluginID = plugin.id
        model.refreshPlugin(plugin.manifest)
    }

    private var composer: some View {
        Composer(
            text: $draft,
            attachment: $attachment,
            actions: model.quickActions.filter(model.display.shows),
            onRun: run,
            isWorking: model.activity != nil,
            canCancel: chatID != nil && model.activity?.chatID == chatID,
            onSend: { text, attachment in
                if let id = model.send(text, in: chatID, projectID: projectID, attachment: attachment) { onSent(id) }
            },
            onCancel: model.cancel)
    }
}

private struct Composer: View {
    /// 누르는 영역보다 작게 그려진 메일 아이콘에 글줄을 맞춘다.
    private static let textInset: CGFloat = 9
    /// 보내기 버튼 오른쪽에도 같은 여백이 보이게 한다.
    private static let sendInset: CGFloat = 5

    private static let documentRequest = "이 문서를 요약해줘"
    private static let audioRequest = "이 음성 메모를 정리해줘"

    @Binding var text: String
    @Binding var attachment: URL?
    let actions: [QuickAction]
    let onRun: (InstalledPlugin) -> Void
    let isWorking: Bool
    /// 답을 기다리는 채팅에서만 중단할 수 있다.
    let canCancel: Bool
    let onSend: (String, URL?) -> Void
    let onCancel: () -> Void
    @FocusState private var isFocused: Bool

    private var canSend: Bool { !isWorking && (text.nonBlank != nil || attachment != nil) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let attachment {
                HStack(spacing: 4) {
                    Label(attachment.lastPathComponent, systemImage: "doc.text").lineLimit(1).truncationMode(.middle)
                    IconButton(title: "파일 빼기", systemImage: "xmark") { self.attachment = nil }
                }
                .foregroundStyle(Theme.accent)
                .padding(.leading, Self.textInset)
            }
            TextField(attachment == nil ? "OrchestrAI에게 맡기기" : "비워 두면 요약합니다. 궁금한 것을 물어봐도 됩니다", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1...6)
                .focused($isFocused)
                .onSubmit(send)
                .padding(.horizontal, Self.textInset)
                .padding(.top, 6)
            HStack {
                // 버튼이 많으면 옆으로 밀어서 본다.
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(actions) { button($0) }
                    }
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(HitAreaButtonStyle(horizontalPadding: 8))
                }
                .scrollIndicators(.hidden)
                .fixedSize(horizontal: false, vertical: true)
                if canCancel {
                    IconButton(title: "중지", systemImage: "stop.circle.fill", font: .title, action: onCancel)
                } else {
                    IconButton(title: "보내기", systemImage: "arrow.up.circle.fill", font: .title, action: send)
                        .disabled(!canSend)
                }
            }
            .padding(.trailing, Self.sendInset)
        }
        .padding(14)
        .background { InputBackdrop(color: .black.opacity(0.55), cornerRadius: 20) { isFocused = true } }
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.16)) }
        .onAppear { isFocused = true }
    }

    @ViewBuilder private func button(_ action: QuickAction) -> some View {
        switch action {
        case .mail:
            Button(action.title, systemImage: action.systemImage) { onSend("오늘 온 메일 정리해줘", nil) }.disabled(isWorking)
        case .file:
            Button(action.title, systemImage: action.systemImage) { attachment = chooseFile(.item) ?? attachment }
                .help("문서나 음성 메모를 정리하거나 질문에 답합니다. 파일을 여기에 끌어다 놓아도 됩니다")
        case .plugin(let plugin):
            Button(action.title, systemImage: action.systemImage) { onRun(plugin) }
        }
    }

    private func send() {
        guard canSend else { return }
        let isAudio = attachment.map(AudioTranscriber.isAudio) ?? false
        onSend(text.nonBlank ?? (isAudio ? Self.audioRequest : Self.documentRequest), attachment)
        text = ""
        attachment = nil
    }
}

extension View {
    /// 권한 거부처럼 특정 채팅에 속하지 않는 문제를 보여 준다.
    func noticeAlert(_ model: AppModel) -> some View {
        alert(
            "확인이 필요합니다",
            isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })
        ) {
            Button("확인") {}
        } message: {
            Text(model.notice ?? "")
        }
    }
}
