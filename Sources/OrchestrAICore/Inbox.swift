import Foundation

/// 사용자의 결정을 기다리거나 이미 결정한 메일 요약.
public struct InboxItem: Codable, Equatable, Identifiable, Sendable {
    /// 끝내 읽히지 않는 메일도 있으므로, 모델이 무한히 시도하지 않게 한다.
    static let maxAttempts = 3
    fileprivate static let day: TimeInterval = 24 * 60 * 60

    public let mail: MailDigestItem
    /// 사용자가 확인했다고 표시한 메일.
    public let isDone: Bool
    let attempts: Int

    public var id: String { mail.id }

    /// 아직 추가할 수 있는 일정.
    public func openEvent(at now: Date, calendar: Calendar) -> EventProposal? {
        guard let event = mail.event, event.status == .pending, !event.draft.isOver(at: now, calendar: calendar)
        else { return nil }
        return event
    }

    public func needsDecision(at now: Date, calendar: Calendar) -> Bool {
        guard !isDecided else { return false }
        return openEvent(at: now, calendar: calendar) != nil || needsReading
    }

    /// 일정에 대해 결정하면 그 메일 전체를 처리한 것으로 본다.
    public var isDecided: Bool { isDone || (mail.event.map { $0.status != .pending } ?? false) }
    fileprivate var needsReading: Bool { mail.status == .high || mail.status == .failed }
    /// 이미 일정이 있는 메일은 건드리지 않는다. 사용자가 고쳤을 수 있다.
    fileprivate var needsRetry: Bool { !isDecided && !mail.isReusable && mail.event == nil }

    fileprivate func mayStillMatter(at now: Date) -> Bool {
        if !isDecided, needsReading { return true }
        // 저장한 일정은 브리핑에 계속 필요하다. 종일 일정의 끝은 마지막 날이 시작하는 시각이므로
        // 하루를 더 준다.
        guard let event = mail.event, event.status != .dismissed else { return false }
        return event.draft.end + Self.day > now
    }

    fileprivate func with(mail: MailDigestItem? = nil, isDone: Bool? = nil, attempts: Int? = nil) -> InboxItem {
        InboxItem(mail: mail ?? self.mail, isDone: isDone ?? self.isDone, attempts: attempts ?? self.attempts)
    }
}

extension ChatLibrary {
    /// 처리한 메일을 기억하는 기간. 메일은 최근 하루치만 읽으므로 중복을 막기에 충분하다.
    private static let memory: TimeInterval = 7 * InboxItem.day

    /// 새 요약을 끝에 붙여, 화면에 이미 있는 것이 움직이지 않게 한다.
    /// 이미 있는 메일은 사용자의 수정과 결정을 유지한다.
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

    /// 자동 처리에서 이 메일에 모델을 쓸 필요가 있는지 여부.
    public func needsSummary(_ mail: MailMessage) -> Bool {
        guard let known = inbox.first(where: { $0.mail.isSameMail(as: mail) }) else { return true }
        return known.needsRetry && known.attempts < InboxItem.maxAttempts
    }

    func replacingInboxEvent(of mailID: String?, with event: EventProposal) -> ChatLibrary {
        with(inbox: inbox.map { $0.id == mailID ? $0.with(mail: $0.mail.with(event: event)) : $0 })
    }
}
