import Foundation

/// 일정 초안과 그에 대한 사용자의 결정.
public struct EventProposal: Codable, Equatable, Sendable {
    public let draft: EventDraft
    public let status: EventStatus

    public init(draft: EventDraft, status: EventStatus) {
        self.draft = draft
        self.status = status
    }
}

/// 제안된 일정이 보이는 곳. 독립된 메시지, 요약 속의 메일 한 통, 또는 승인함이다.
public struct EventLocation: Hashable, Sendable {
    enum Place: Hashable, Sendable {
        case message(chatID: UUID, messageID: UUID)
        case inbox
    }

    let place: Place
    public let mailID: String?

    public init(chatID: UUID, messageID: UUID, mailID: String? = nil) {
        self.place = .message(chatID: chatID, messageID: messageID)
        self.mailID = mailID
    }

    public init(inboxMailID: String) {
        self.place = .inbox
        self.mailID = inboxMailID
    }
}

extension ChatMessage.Content {
    /// 메일 요약 메시지에 담긴 항목. 다른 메시지면 비어 있다.
    var digestItems: [MailDigestItem] {
        guard case .digest(let items, _) = self else { return [] }
        return items
    }

    func event(mailID: String?) -> EventProposal? {
        switch self {
        case .event(let draft, let status) where mailID == nil:
            EventProposal(draft: draft, status: status)
        default:
            digestItems.first { $0.id == mailID }?.event
        }
    }

    func replacingEvent(mailID: String?, with event: EventProposal) -> ChatMessage.Content {
        switch self {
        case .event where mailID == nil:
            .event(event.draft, event.status)
        case .digest(let items, let totalCount):
            .digest(items.map { $0.id == mailID ? $0.with(event: event) : $0 }, totalCount: totalCount)
        default:
            self
        }
    }
}

extension ChatLibrary {
    public func event(at location: EventLocation) -> EventProposal? {
        switch location.place {
        case .inbox: mail(at: location)?.event
        case .message: message(at: location)?.content.event(mailID: location.mailID)
        }
    }

    /// 일정을 찾은 메일. 사용자가 직접 입력한 일정이면 nil.
    public func mail(at location: EventLocation) -> MailDigestItem? {
        switch location.place {
        case .inbox:
            return inbox.first { $0.id == location.mailID }?.mail
        case .message:
            return message(at: location)?.content.digestItems.first { $0.id == location.mailID }
        }
    }

    public func replacingEvent(at location: EventLocation, with event: EventProposal) -> ChatLibrary {
        let mail = mail(at: location)
        let updated = replacingOneEvent(at: location, with: event)
        return mail.map { updated.settlingEvents(of: $0, with: event) } ?? updated
    }

    private func replacingOneEvent(at location: EventLocation, with event: EventProposal) -> ChatLibrary {
        switch location.place {
        case .inbox:
            return replacingInboxEvent(of: location.mailID, with: event)
        case .message(let chatID, _):
            guard let chat = chat(chatID), let message = message(at: location) else { return self }
            let content = message.content.replacingEvent(mailID: location.mailID, with: event)
            return saving(chat.replacing(message.id, with: content))
        }
    }

    /// 수정이나 결정을 같은 메일의 다른 사본에도 모두 적용한다. 그래서 사본끼리 어긋나지 않고
    /// 같은 일정을 두 번 저장할 수 없다.
    public func settlingEvents(of mail: MailDigestItem, with event: EventProposal) -> ChatLibrary {
        func settle(_ item: MailDigestItem) -> MailDigestItem {
            item.isSameMail(as: mail) && item.event?.status == .pending ? item.with(event: event) : item
        }
        let settledChats = chats.map { chat in
            chat.messages.reduce(chat) { chat, message in
                guard case .digest(let items, let totalCount) = message.content else { return chat }
                let settled = items.map(settle)
                return settled == items ? chat : chat.replacing(message.id, with: .digest(settled, totalCount: totalCount))
            }
        }
        let isOpenInInbox = inbox.contains { settle($0.mail) != $0.mail }
        let updated = with(chats: settledChats)
        return isOpenInInbox ? updated.replacingInboxEvent(of: mail.id, with: event) : updated
    }

    /// 모든 채팅의 메일 요약을 오래된 순서로 놓고, 그 뒤에 승인함을 붙인 목록.
    public var digestedMail: [MailDigestItem] {
        chats.flatMap(\.messages).sorted { $0.date < $1.date }.flatMap(\.content.digestItems)
            + inbox.map(\.mail)
    }

    /// 같은 메일을 다시 요약해도 이전의 결정과 수정을 유지한다.
    public func carryingOverEvents(to items: [MailDigestItem]) -> [MailDigestItem] {
        let digested = digestedMail
        return items.map { item in
            let earlier = digested.filter { $0.isSameMail(as: item) }.compactMap(\.event)
            let decided = earlier.first { $0.status == .saved } ?? earlier.first { $0.status == .dismissed }
            // 결정하지 않은 일정은 새 요약에도 일정이 있을 때만 남긴다.
            let known = decided ?? (item.event == nil ? nil : earlier.last)
            return known.map(item.with(event:)) ?? item
        }
    }

    private func message(at location: EventLocation) -> ChatMessage? {
        guard case .message(let chatID, let messageID) = location.place else { return nil }
        return chat(chatID)?.messages.first { $0.id == messageID }
    }
}
