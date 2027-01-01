import Foundation

/// 같은 종류의 요청은 한 채팅에 모아, 사이드바가 비슷한 채팅으로 채워지지 않게 한다.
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
    /// 종류가 생기기 전의 채팅은 담긴 내용으로 알아본다.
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
    /// 방금 새 채팅을 시작한 요청을 같은 프로젝트의 같은 종류 채팅으로 옮긴다.
    /// 그런 채팅이 없으면 새 채팅이 그 역할을 맡는다. 이미 이어 오던 채팅은 그대로 둔다.
    public func filing(_ id: UUID, as kind: ChatKind) -> (library: ChatLibrary, chatID: UUID) {
        guard let chat = chat(id), chat.messages.count == 1 else { return (self, id) }
        let home = chats(in: chat.projectID).first { $0.id != id && $0.kind == kind }
        guard let home else { return (saving(chat.with(filedKind: kind)), id) }
        let joined = home.with(messages: home.messages + chat.messages, filedKind: kind)
        return (removingChat(id).saving(joined), home.id)
    }
}
