import OrchestrAICore
import SwiftUI

/// The message list, shared by the main window and the menu bar.
struct Transcript: View {
    private static let endID = "end"
    /// Mail and event chats keep growing, so only the latest part is drawn until the user asks for more.
    private static let pageSize = 40
    let model: AppModel
    let chat: Chat
    let maxWidth: CGFloat
    @State private var visibleCount = Self.pageSize

    private var messages: [ChatMessage] { chat.messages.suffix(visibleCount) + (activity?.partial.map { [$0] } ?? []) }

    /// The first message of each day gets a date above it.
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

private struct ActivityRow: View {
    let status: String

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            FactoryView(pixelSize: 1, isBusy: true)
            Text(status).foregroundStyle(.secondary)
        }
    }
}

private struct MessageRow: View {
    let model: AppModel
    let chatID: UUID
    let message: ChatMessage
    /// Still being written.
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
        case .failure(let text):
            Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.red).textSelection(.enabled)
        }
    }
}

struct Composer: View {
    /// Lines the text up with the drawn mail icon, which sits inside its larger click area.
    private static let textInset: CGFloat = 9
    /// Gives the send button the same visible margin on the right.
    private static let sendInset: CGFloat = 5

    let isWorking: Bool
    /// Only the chat that is waiting for an answer can stop it.
    let canCancel: Bool
    let onSend: (String) -> Void
    let onCancel: () -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var canSend: Bool { !isWorking && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("OrchestrAI에게 맡기기", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1...6)
                .focused($isFocused)
                .onSubmit(send)
                .padding(.horizontal, Self.textInset)
                .padding(.top, 6)
            HStack {
                Button("메일 정리", systemImage: "envelope") { onSend("오늘 온 메일 정리해줘") }
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(HitAreaButtonStyle(horizontalPadding: 8))
                    .disabled(isWorking)
                Spacer()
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

    private func send() {
        guard canSend else { return }
        onSend(text)
        text = ""
    }
}

extension View {
    /// Shows problems that do not belong to one chat, such as a denied permission.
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
