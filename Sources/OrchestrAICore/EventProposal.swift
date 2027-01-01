import Foundation

/// An event draft together with what the user decided about it.
public struct EventProposal: Codable, Equatable, Sendable {
    public let draft: EventDraft
    public let status: EventStatus

    public init(draft: EventDraft, status: EventStatus) {
        self.draft = draft
        self.status = status
    }
}

/// Where a proposed event is shown: a message of its own, or one mail inside a digest.
public struct EventLocation: Hashable, Sendable {
    public let chatID: UUID
    public let messageID: UUID
    public let mailID: String?

    public init(chatID: UUID, messageID: UUID, mailID: String? = nil) {
        self.chatID = chatID
        self.messageID = messageID
        self.mailID = mailID
    }
}

extension ChatMessage.Content {
    func event(mailID: String?) -> EventProposal? {
        switch self {
        case .event(let draft, let status) where mailID == nil:
            EventProposal(draft: draft, status: status)
        case .digest(let items, _):
            items.first { $0.id == mailID }?.event
        default:
            nil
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
        message(at: location)?.content.event(mailID: location.mailID)
    }

    public func replacingEvent(at location: EventLocation, with event: EventProposal) -> ChatLibrary {
        guard let chat = chat(location.chatID), let message = message(at: location) else { return self }
        let content = message.content.replacingEvent(mailID: location.mailID, with: event)
        let updated = saving(chat.replacing(message.id, with: content))
        guard event.status != .pending, case .digest(let items, _) = content,
            let mail = items.first(where: { $0.id == location.mailID })
        else { return updated }
        return updated.settlingPendingEvents(of: mail, with: event)
    }

    /// Applies a decision to every other digest of the same mail, so that its event cannot be saved twice.
    private func settlingPendingEvents(of mail: MailDigestItem, with event: EventProposal) -> ChatLibrary {
        ChatLibrary(projects: projects, chats: chats.map { chat in
            chat.messages.reduce(chat) { chat, message in
                guard case .digest(let items, let totalCount) = message.content else { return chat }
                let settled = items.map { $0.isSameMail(as: mail) && $0.event?.status == .pending ? $0.with(event: event) : $0 }
                return settled == items ? chat : chat.replacing(message.id, with: .digest(settled, totalCount: totalCount))
            }
        })
    }

    /// Every mail summary in every chat, oldest first.
    public var digestedMail: [MailDigestItem] {
        chats.flatMap(\.messages).sorted { $0.date < $1.date }.flatMap { message -> [MailDigestItem] in
            guard case .digest(let items, _) = message.content else { return [] }
            return items
        }
    }

    /// Keeps earlier decisions when the same mail is summarized again, so that an event is not offered twice.
    public func carryingOverHandledEvents(to items: [MailDigestItem]) -> [MailDigestItem] {
        let digested = digestedMail
        return items.map { item in
            let earlier = digested.filter { $0.isSameMail(as: item) }.compactMap(\.event)
            let handled = earlier.first { $0.status == .saved } ?? earlier.first { $0.status == .dismissed }
            return handled.map(item.with(event:)) ?? item
        }
    }

    private func message(at location: EventLocation) -> ChatMessage? {
        chat(location.chatID)?.messages.first { $0.id == location.messageID }
    }
}
