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

/// Where a proposed event is shown: a message of its own, one mail inside a digest, or the inbox.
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
        switch location.place {
        case .inbox: mail(at: location)?.event
        case .message: message(at: location)?.content.event(mailID: location.mailID)
        }
    }

    /// The mail an event came from, or nil for an event the user typed.
    public func mail(at location: EventLocation) -> MailDigestItem? {
        switch location.place {
        case .inbox:
            return inbox.first { $0.id == location.mailID }?.mail
        case .message:
            guard case .digest(let items, _) = message(at: location)?.content else { return nil }
            return items.first { $0.id == location.mailID }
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

    /// Applies an edit or decision to every other copy of the same mail. The copies never disagree,
    /// and an event cannot be saved twice.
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

    /// Every mail summary in every chat, oldest first, and then the inbox.
    public var digestedMail: [MailDigestItem] {
        chats.flatMap(\.messages).sorted { $0.date < $1.date }.flatMap { message -> [MailDigestItem] in
            guard case .digest(let items, _) = message.content else { return [] }
            return items
        } + inbox.map(\.mail)
    }

    /// Keeps earlier decisions and edits when the same mail is summarized again.
    public func carryingOverEvents(to items: [MailDigestItem]) -> [MailDigestItem] {
        let digested = digestedMail
        return items.map { item in
            let earlier = digested.filter { $0.isSameMail(as: item) }.compactMap(\.event)
            let decided = earlier.first { $0.status == .saved } ?? earlier.first { $0.status == .dismissed }
            // An open event is only kept while the new summary still offers one.
            let known = decided ?? (item.event == nil ? nil : earlier.last)
            return known.map(item.with(event:)) ?? item
        }
    }

    private func message(at location: EventLocation) -> ChatMessage? {
        guard case .message(let chatID, let messageID) = location.place else { return nil }
        return chat(chatID)?.messages.first { $0.id == messageID }
    }
}
