import Foundation

/// Requests of the same kind share one chat, so the sidebar does not fill up with look-alikes.
public enum ChatKind: String, Codable, Sendable {
    case mail, events

    var title: String {
        switch self {
        case .mail: "메일 정리"
        case .events: "일정"
        }
    }
}

extension Chat {
    /// Chats from before kinds existed are recognized by what they contain.
    public var kind: ChatKind? { filedKind ?? inferredKind }

    private var inferredKind: ChatKind? {
        let answers = messages.filter { $0.role == .assistant }.compactMap { message -> ChatMessage.Content? in
            if case .failure = message.content { return nil }
            return message.content
        }
        guard !answers.isEmpty else { return nil }
        if answers.allSatisfy({ if case .digest = $0 { true } else { false } }) { return .mail }
        if answers.allSatisfy({ if case .event = $0 { true } else { false } }) { return .events }
        return nil
    }
}

extension ChatLibrary {
    /// Moves a request that just started a new chat into the chat of its kind, in the same project.
    /// Without one, the new chat becomes it. A chat that was already going stays as it is.
    public func filing(_ id: UUID, as kind: ChatKind) -> (library: ChatLibrary, chatID: UUID) {
        guard let chat = chat(id), chat.messages.count == 1 else { return (self, id) }
        let home = chats(in: chat.projectID).first { $0.id != id && $0.kind == kind }
        guard let home else { return (saving(chat.with(filedKind: kind)), id) }
        let joined = home.with(messages: home.messages + chat.messages, filedKind: kind)
        return (removingChat(id).saving(joined), home.id)
    }
}
