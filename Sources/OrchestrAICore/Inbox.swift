import Foundation

/// A summarized mail waiting for the user's decision, or already decided.
public struct InboxItem: Codable, Equatable, Identifiable, Sendable {
    /// Some mail never gets readable, so the model does not try forever.
    static let maxAttempts = 3

    public let mail: MailDigestItem
    /// The user marked the mail as done.
    public let isDone: Bool
    let attempts: Int

    public var id: String { mail.id }

    /// An event the user can still add.
    public func openEvent(at now: Date, calendar: Calendar) -> EventProposal? {
        guard let event = mail.event, event.status == .pending, !event.draft.isOver(at: now, calendar: calendar)
        else { return nil }
        return event
    }

    public func needsDecision(at now: Date, calendar: Calendar) -> Bool {
        guard !isDecided else { return false }
        return openEvent(at: now, calendar: calendar) != nil || needsReading
    }

    /// Deciding about the event settles the whole mail.
    public var isDecided: Bool { isDone || (mail.event.map { $0.status != .pending } ?? false) }
    fileprivate var needsReading: Bool { mail.status == .high || mail.status == .failed }
    /// Mail that already has an event is left alone: the user may have corrected it.
    fileprivate var needsRetry: Bool { !isDecided && !mail.isReusable && mail.event == nil }

    fileprivate func mayStillMatter(at now: Date) -> Bool {
        guard !isDecided else { return false }
        // An all-day event ends at the start of its last day, so it gets one more day.
        return needsReading || (mail.event.map { $0.draft.end + 24 * 60 * 60 > now } ?? false)
    }

    fileprivate func with(mail: MailDigestItem? = nil, isDone: Bool? = nil, attempts: Int? = nil) -> InboxItem {
        InboxItem(mail: mail ?? self.mail, isDone: isDone ?? self.isDone, attempts: attempts ?? self.attempts)
    }
}

extension ChatLibrary {
    /// How long settled mail is remembered. Mail is only read for a day, so this is plenty to avoid repeats.
    private static let memory: TimeInterval = 7 * 24 * 60 * 60

    /// Adds new summaries at the end, so that nothing already on screen moves.
    /// Mail that is already there keeps the user's edits and decisions.
    public func receiving(_ mails: [MailDigestItem], now: Date) -> ChatLibrary {
        let received = carryingOverEvents(to: mails).reduce(inbox) { inbox, mail in
            guard let known = inbox.first(where: { $0.id == mail.id }) else {
                return inbox + [InboxItem(mail: mail, isDone: false, attempts: 1)]
            }
            let isSame = known.mail.isSameMail(as: mail)
            if isSame, !known.needsRetry { return inbox }
            let isWorse = isSame && mail.status == .failed && known.mail.status != .failed
            let updated = InboxItem(
                mail: isWorse ? known.mail : mail, isDone: false, attempts: isSame ? known.attempts + 1 : 1)
            return inbox.map { $0.id == mail.id ? updated : $0 }
        }
        return with(inbox: received.filter {
            $0.mail.receivedAt > now - Self.memory || $0.mayStillMatter(at: now)
        })
    }

    public func finishingMail(_ id: String) -> ChatLibrary {
        with(inbox: inbox.map { $0.id == id ? $0.with(isDone: true) : $0 })
    }

    /// Whether automatic work should spend the model on this mail.
    public func needsSummary(_ mail: MailMessage) -> Bool {
        guard let known = inbox.first(where: { $0.id == mail.id && $0.mail.receivedAt == mail.receivedAt }) else { return true }
        return known.needsRetry && known.attempts < InboxItem.maxAttempts
    }

    func replacingInboxEvent(of mailID: String?, with event: EventProposal) -> ChatLibrary {
        with(inbox: inbox.map { $0.id == mailID ? $0.with(mail: $0.mail.with(event: event)) : $0 })
    }
}
